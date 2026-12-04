begin;

alter table growth_internal.home_slides
  add column image_ml bytea,
  add column mime_ml text,
  add column campaign_id uuid references public.campaigns(id) on delete set null,
  add constraint home_slide_ml_image_valid check (
    (image_ml is null and mime_ml is null) or
    (kind = 'image' and image_ml is not null and mime_ml is not null and mime_ml in ('image/png','image/jpeg') and octet_length(image_ml) between 24 and 524288)
  );

-- Legacy admin clients can change the destination with the original RPC.
-- Clear the target when it no longer applies.
create function growth_internal.clear_home_slide_campaign() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.destination <> 'tasks' then new.campaign_id := null; end if;
 return new;
end $$;
create trigger clear_home_slide_campaign before update of destination on growth_internal.home_slides
 for each row execute function growth_internal.clear_home_slide_campaign();

-- Deleted rows are kept outside the live list, so older readers, ordering and
-- the existing eight-image limit retain their original behavior.
create table growth_internal.home_slide_recycle as select * from growth_internal.home_slides with no data;
alter table growth_internal.home_slide_recycle add primary key (id);
alter table growth_internal.home_slide_recycle add column deleted_at timestamptz not null default now();
alter table growth_internal.home_slide_recycle enable row level security;
revoke all on growth_internal.home_slide_recycle from public, anon, authenticated, service_role;
create table growth_internal.home_slide_recycle_activity (
 slide_id uuid not null references growth_internal.home_slide_recycle(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 activity_day date not null, viewed boolean not null, clicked boolean not null,
 primary key (slide_id, user_id, activity_day)
);
alter table growth_internal.home_slide_recycle_activity enable row level security;
revoke all on growth_internal.home_slide_recycle_activity from public, anon, authenticated, service_role;

create or replace function public.admin_delete_home_slide(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 perform pg_advisory_xact_lock(hashtext('freelan_home_slides'));
 insert into growth_internal.home_slide_recycle
 select s.*, now() from growth_internal.home_slides s where s.id=p_id;
 if not found then raise exception 'Slide not found'; end if;
 insert into growth_internal.home_slide_recycle_activity
 select a.slide_id,a.user_id,a.activity_day,a.viewed,a.clicked from growth_internal.home_slide_activity a where a.slide_id=p_id;
 delete from growth_internal.home_slides where id=p_id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Home slide deleted',p_id);
end $$;

create function public.admin_recycled_home_slides() returns table(id uuid,kind text,title text,deleted_at timestamptz)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select r.id,r.kind,r.title,r.deleted_at from growth_internal.home_slide_recycle r order by r.deleted_at desc;
end $$;

create function public.admin_restore_home_slide(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r growth_internal.home_slide_recycle%rowtype; next_order integer;
begin
 perform growth_internal.require_admin_editor();
 perform pg_advisory_xact_lock(hashtext('freelan_home_slides'));
 select * into r from growth_internal.home_slide_recycle where id=p_id for update;
 if not found then raise exception 'Slide not found'; end if;
 if r.kind='image' and (select count(*) from growth_internal.home_slides where kind='image') >= 8 then raise exception 'Slide limit reached'; end if;
 select coalesce(max(sort_order),0)+1 into next_order from growth_internal.home_slides;
 insert into growth_internal.home_slides(id,kind,title,image_data,mime,enabled,sort_order,created_at,is_draft,starts_at,ends_at,destination,image_ml,mime_ml,campaign_id)
 values(r.id,r.kind,r.title,r.image_data,r.mime,false,next_order,r.created_at,true,r.starts_at,r.ends_at,r.destination,r.image_ml,r.mime_ml,
   (select c.id from public.campaigns c where c.id=r.campaign_id));
 insert into growth_internal.home_slide_activity select a.slide_id,a.user_id,a.activity_day,a.viewed,a.clicked from growth_internal.home_slide_recycle_activity a where a.slide_id=p_id and a.activity_day >= (now() at time zone 'UTC')::date-29;
 delete from growth_internal.home_slide_recycle where id=p_id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Home slide restored as draft',p_id);
end $$;

create function public.admin_purge_home_slide(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 delete from growth_internal.home_slide_recycle where id=p_id;
 if not found then raise exception 'Slide not found'; end if;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Home slide permanently deleted',p_id);
end $$;

create function public.admin_duplicate_home_slide(p_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare s growth_internal.home_slides%rowtype; new_id uuid; next_order integer;
begin
 perform growth_internal.require_admin_editor();
 perform pg_advisory_xact_lock(hashtext('freelan_home_slides'));
 select * into s from growth_internal.home_slides where id=p_id;
 if not found then raise exception 'Slide not found'; end if;
 if s.kind='image' and (select count(*) from growth_internal.home_slides where kind='image') >= 8 then raise exception 'Slide limit reached'; end if;
 select coalesce(max(sort_order),0)+1 into next_order from growth_internal.home_slides;
 insert into growth_internal.home_slides(kind,title,image_data,mime,enabled,sort_order,is_draft,destination,image_ml,mime_ml,campaign_id)
 values(s.kind,left(s.title,73)||' (copy)',s.image_data,s.mime,false,next_order,true,s.destination,s.image_ml,s.mime_ml,s.campaign_id) returning id into new_id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Home slide duplicated',new_id);
 return new_id;
end $$;

-- Keep the old update API intact; this wrapper commits all settings atomically.
create function public.admin_update_home_slide_advanced(p_id uuid,p_title text,p_mime text,p_base64 text,p_draft boolean,p_enabled boolean,p_starts_at timestamptz,p_ends_at timestamptz,p_destination text,p_ml_mime text,p_ml_base64 text,p_clear_ml boolean,p_campaign uuid) returns void
language plpgsql security definer set search_path='' as $$
declare v_ml bytea;
begin
 perform growth_internal.require_admin_editor();
 if p_clear_ml is null or (p_clear_ml and p_ml_base64 is not null) or
   (p_campaign is not null and (p_destination <> 'tasks' or not exists(select 1 from public.campaigns where id=p_campaign))) then raise exception 'Invalid slide settings'; end if;
 if p_ml_base64 is not null then
   if p_ml_mime is null or p_ml_mime not in ('image/png','image/jpeg') or length(p_ml_base64)>699052 then raise exception 'Invalid Malayalam image'; end if;
   begin v_ml:=pg_catalog.decode(p_ml_base64,'base64'); exception when others then raise exception 'Invalid Malayalam image'; end;
   if octet_length(v_ml) not between 24 and 524288 or
     (p_ml_mime='image/png' and substring(v_ml from 1 for 8)<>decode('89504e470d0a1a0a','hex')) or
     (p_ml_mime='image/jpeg' and substring(v_ml from 1 for 3)<>decode('ffd8ff','hex')) then raise exception 'Invalid Malayalam image'; end if;
 elsif p_ml_mime is not null then raise exception 'Invalid Malayalam image'; end if;
 perform public.admin_update_home_slide(p_id,p_title,p_mime,p_base64,p_draft,p_enabled,p_starts_at,p_ends_at,p_destination);
 update growth_internal.home_slides set
   image_ml=case when p_clear_ml then null else coalesce(v_ml,image_ml) end,
   mime_ml=case when p_clear_ml then null else coalesce(p_ml_mime,mime_ml) end,
   campaign_id=p_campaign where id=p_id;
end $$;

create function public.admin_home_slide_advanced() returns table(id uuid,image_ml_base64 text,mime_ml text,campaign_id uuid)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select s.id,pg_catalog.replace(pg_catalog.encode(s.image_ml,'base64'), E'\n',''),s.mime_ml,s.campaign_id from growth_internal.home_slides s;
end $$;
create function public.home_slide_advanced() returns table(id uuid,image_ml_base64 text,mime_ml text,campaign_id uuid)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 return query select s.id,pg_catalog.replace(pg_catalog.encode(s.image_ml,'base64'), E'\n',''),s.mime_ml,
 case when exists (select 1 from public.campaigns c where c.id=s.campaign_id and
   (c."ownerId"=auth.uid() or c."createdAt"<=statement_timestamp()-interval '1 minute'))
 then s.campaign_id else null end
 from growth_internal.home_slides s
 where s.enabled and not s.is_draft and (s.starts_at is null or s.starts_at<=now()) and (s.ends_at is null or s.ends_at>now());
end $$;

create function public.admin_home_slide_report(p_days integer) returns table(id uuid,viewers bigint,clickers bigint)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 if p_days is null or p_days not in (7,14,30) then raise exception 'Invalid report period'; end if;
 return query select s.id,count(distinct a.user_id) filter (where a.viewed),count(distinct a.user_id) filter (where a.clicked)
 from growth_internal.home_slides s left join growth_internal.home_slide_activity a on a.slide_id=s.id and a.activity_day >= (now() at time zone 'UTC')::date-(p_days-1)
 group by s.id;
end $$;

revoke all on function public.admin_recycled_home_slides(),public.admin_restore_home_slide(uuid),public.admin_purge_home_slide(uuid),public.admin_duplicate_home_slide(uuid),public.admin_update_home_slide_advanced(uuid,text,text,text,boolean,boolean,timestamptz,timestamptz,text,text,text,boolean,uuid),public.admin_home_slide_advanced(),public.home_slide_advanced(),public.admin_home_slide_report(integer) from public,anon;
grant execute on function public.admin_recycled_home_slides(),public.admin_restore_home_slide(uuid),public.admin_purge_home_slide(uuid),public.admin_duplicate_home_slide(uuid),public.admin_update_home_slide_advanced(uuid,text,text,text,boolean,boolean,timestamptz,timestamptz,text,text,text,boolean,uuid),public.admin_home_slide_advanced(),public.home_slide_advanced(),public.admin_home_slide_report(integer) to authenticated;
commit;
