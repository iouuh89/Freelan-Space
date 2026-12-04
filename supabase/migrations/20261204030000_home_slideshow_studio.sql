begin;

alter table growth_internal.home_slides
  add column is_draft boolean not null default false,
  add column starts_at timestamptz,
  add column ends_at timestamptz,
  add column destination text not null default 'none' check (destination in ('none','tasks','campaigns','wallet','referrals')),
  add constraint home_slide_schedule_valid check (starts_at is null or ends_at is null or starts_at < ends_at);

-- Keep the existing RPC shape for installed clients while applying the schedule.
create or replace function public.home_slides() returns table(id uuid,kind text,title text,mime text,image_base64 text,sort_order integer)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 return query select s.id,s.kind,s.title,s.mime,pg_catalog.replace(pg_catalog.encode(s.image_data,'base64'), E'\n', ''),s.sort_order
 from growth_internal.home_slides s where s.enabled and not s.is_draft
 and (s.starts_at is null or s.starts_at <= now()) and (s.ends_at is null or s.ends_at > now()) order by s.sort_order;
end $$;

create or replace function public.admin_set_home_slide_enabled(p_id uuid,p_enabled boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_enabled is null then raise exception 'Invalid slide'; end if;
 update growth_internal.home_slides set enabled=p_enabled, is_draft=case when p_enabled then false else is_draft end where id=p_id;
 if not found then raise exception 'Slide not found'; end if;
 insert into growth_internal.admin_operations_audit(actor_id,action) values (auth.uid(),case when p_enabled then 'Home slide enabled' else 'Home slide hidden' end);
end $$;

create table growth_internal.home_slide_activity (
 slide_id uuid not null references growth_internal.home_slides(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 activity_day date not null,
 viewed boolean not null default false,
 clicked boolean not null default false,
 primary key(slide_id,user_id,activity_day)
);
alter table growth_internal.home_slide_activity enable row level security;
revoke all on growth_internal.home_slide_activity from public,anon,authenticated,service_role;
create index home_slide_activity_day_idx on growth_internal.home_slide_activity(activity_day);

create function public.admin_home_slide_details() returns table(id uuid,is_draft boolean,starts_at timestamptz,ends_at timestamptz,destination text,viewers bigint,clickers bigint)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select s.id,s.is_draft,s.starts_at,s.ends_at,s.destination,
 (select count(distinct a.user_id) from growth_internal.home_slide_activity a where a.slide_id=s.id and a.activity_day >= (now() at time zone 'UTC')::date-29 and a.viewed),
 (select count(distinct a.user_id) from growth_internal.home_slide_activity a where a.slide_id=s.id and a.activity_day >= (now() at time zone 'UTC')::date-29 and a.clicked)
 from growth_internal.home_slides s order by s.sort_order;
end $$;

create function public.home_slide_destinations() returns table(id uuid,destination text)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 return query select s.id,s.destination from growth_internal.home_slides s
 where s.enabled and not s.is_draft and (s.starts_at is null or s.starts_at<=now()) and (s.ends_at is null or s.ends_at>now());
end $$;

create function public.record_home_slide_activity(p_id uuid,p_event text) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 if p_event is null or p_event not in ('view','click') then raise exception 'Invalid event'; end if;
 if not exists(select 1 from growth_internal.home_slides s where s.id=p_id and s.enabled and not s.is_draft
   and (s.starts_at is null or s.starts_at<=now()) and (s.ends_at is null or s.ends_at>now())
   and (p_event='view' or s.kind in ('referral','earnings') or s.destination<>'none')) then return; end if;
 delete from growth_internal.home_slide_activity where activity_day < (now() at time zone 'UTC')::date-29;
 insert into growth_internal.home_slide_activity(slide_id,user_id,activity_day,viewed,clicked)
 values(p_id,auth.uid(),(now() at time zone 'UTC')::date,true,p_event='click')
 on conflict(slide_id,user_id,activity_day) do update set viewed=true,clicked=growth_internal.home_slide_activity.clicked or excluded.clicked;
end $$;

create function public.admin_create_home_slide_draft(p_title text,p_mime text,p_base64 text) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 perform growth_internal.require_admin_editor();
 v_id := public.admin_add_home_slide(p_title,p_mime,p_base64);
 update growth_internal.home_slides set enabled=false,is_draft=true where id=v_id;
 return v_id;
end $$;

create function public.admin_update_home_slide(p_id uuid,p_title text,p_mime text,p_base64 text,p_draft boolean,p_enabled boolean,p_starts_at timestamptz,p_ends_at timestamptz,p_destination text) returns void
language plpgsql security definer set search_path='' as $$
declare v_data bytea; v_kind text;
begin
 perform growth_internal.require_admin_editor();
 if p_title is null or char_length(btrim(p_title)) not between 1 and 80 or p_draft is null or p_enabled is null
    or (p_draft and p_enabled) or p_destination is null or p_destination not in ('none','tasks','campaigns','wallet','referrals')
    or (p_starts_at is not null and p_ends_at is not null and p_starts_at>=p_ends_at) then raise exception 'Invalid slide settings'; end if;
 select kind into v_kind from growth_internal.home_slides where id=p_id for update;
 if not found then raise exception 'Slide not found'; end if;
 if p_base64 is not null then
   if v_kind<>'image' or p_mime is null or p_mime not in ('image/png','image/jpeg') or length(p_base64)>699052 then raise exception 'Invalid image'; end if;
   begin v_data:=pg_catalog.decode(p_base64,'base64'); exception when others then raise exception 'Invalid image'; end;
   if octet_length(v_data) not between 24 and 524288 or
     (p_mime='image/png' and substring(v_data from 1 for 8)<>decode('89504e470d0a1a0a','hex')) or
     (p_mime='image/jpeg' and substring(v_data from 1 for 3)<>decode('ffd8ff','hex')) then raise exception 'Invalid image'; end if;
 elsif p_mime is not null then raise exception 'Invalid image'; end if;
 update growth_internal.home_slides set title=btrim(p_title), image_data=coalesce(v_data,image_data), mime=coalesce(p_mime,mime),
 is_draft=p_draft,enabled=p_enabled,starts_at=p_starts_at,ends_at=p_ends_at,destination=p_destination where id=p_id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Home slide updated',p_id);
end $$;

create function public.admin_reorder_home_slides(p_ids uuid[]) returns void
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 perform growth_internal.require_admin_editor();
 perform pg_advisory_xact_lock(hashtext('freelan_home_slides'));
 select count(*) into n from growth_internal.home_slides;
 if p_ids is null or cardinality(p_ids)<>n or (select count(distinct id) from unnest(p_ids) id)<>n
    or exists(select 1 from unnest(p_ids) id where not exists(select 1 from growth_internal.home_slides s where s.id=id)) then raise exception 'Slide list changed; refresh and retry'; end if;
 update growth_internal.home_slides s set sort_order=-x.position from (select id,ord::integer as position from unnest(p_ids) with ordinality as t(id,ord)) x where s.id=x.id;
 update growth_internal.home_slides set sort_order=-sort_order;
 insert into growth_internal.admin_operations_audit(actor_id,action) values(auth.uid(),'Home slides reordered');
end $$;

revoke all on function public.admin_home_slide_details(),public.home_slide_destinations(),public.record_home_slide_activity(uuid,text),public.admin_create_home_slide_draft(text,text,text),public.admin_update_home_slide(uuid,text,text,text,boolean,boolean,timestamptz,timestamptz,text),public.admin_reorder_home_slides(uuid[]) from public,anon;
grant execute on function public.admin_home_slide_details(),public.home_slide_destinations(),public.record_home_slide_activity(uuid,text),public.admin_create_home_slide_draft(text,text,text),public.admin_update_home_slide(uuid,text,text,text,boolean,boolean,timestamptz,timestamptz,text),public.admin_reorder_home_slides(uuid[]) to authenticated;
commit;
