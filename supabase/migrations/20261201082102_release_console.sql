begin;

-- Extra recipients extend an existing targeted release without changing the
-- global release or its referral URL. No client has direct table access.
create table growth_internal.app_release_recipients (
  release_id uuid not null references public.app_releases(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primary key (release_id, user_id)
);
alter table growth_internal.app_release_recipients enable row level security;
revoke all on growth_internal.app_release_recipients from public, anon, authenticated;
create function public.app_release_for_current_user(p_release uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from growth_internal.app_release_recipients
                where release_id = p_release and user_id = auth.uid());
$$;
revoke all on function public.app_release_for_current_user(uuid) from public, anon;
grant execute on function public.app_release_for_current_user(uuid) to authenticated;
drop policy releases_read on public.app_releases;
create policy releases_read on public.app_releases for select to authenticated using (
  public.account_access_allowed() and (target_user_id is null or target_user_id = auth.uid()
    or public.app_release_for_current_user(id))
);

create function public.admin_add_release_recipient(p_release uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.app_releases%rowtype;
begin
  perform growth_internal.require_admin_editor();
  perform pg_catalog.pg_advisory_xact_lock(89110412);
  select * into r from public.app_releases where id=p_release for update;
  if not found or r.target_user_id is null then raise exception 'Targeted release unavailable.'; end if;
  if exists(select 1 from public.app_releases where target_user_id is null and version_code > r.version_code) then
    raise exception 'A newer release is already available to everyone.';
  end if;
  if not exists(select 1 from public.wallets where id=p_user) or exists(select 1 from public.user_access where user_id=p_user and blocked) then
    raise exception 'Choose an active member.';
  end if;
  if p_user = r.target_user_id then return; end if;
  insert into growth_internal.app_release_recipients(release_id,user_id) values(p_release,p_user) on conflict do nothing;
  if found then
    insert into public.notifications(user_id,kind,release_id) values(p_user,'app_update',p_release);
    insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details)
      values(auth.uid(),'Release recipient added',p_release,p_user::text);
  end if;
end $$;
revoke all on function public.admin_add_release_recipient(uuid,uuid) from public,anon;
grant execute on function public.admin_add_release_recipient(uuid,uuid) to authenticated;

create or replace function public.admin_promote_app_release(p_release uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.app_releases%rowtype;
begin
  perform growth_internal.require_admin_editor();
  perform pg_catalog.pg_advisory_xact_lock(89110412);
  select * into r from public.app_releases where id=p_release for update;
  if not found then raise exception 'Release unavailable.'; end if;
  if r.target_user_id is null then return; end if;
  if r.storage_provider <> 'r2' or r.download_url is null then raise exception 'Targeted release has no public download URL.'; end if;
  if exists(select 1 from public.app_releases where target_user_id is null and version_code > r.version_code) then raise exception 'A newer release is already available to everyone.'; end if;
  update public.app_releases set target_user_id=null where id=p_release;
  insert into public.referral_download_link(singleton,url) values(true,r.download_url) on conflict(singleton) do update set url=excluded.url;
  insert into public.notifications(user_id,kind,release_id)
    select w.id,'app_update',p_release from public.wallets w
    where w.id<>r.target_user_id and not exists(select 1 from growth_internal.app_release_recipients x where x.release_id=p_release and x.user_id=w.id)
      and not exists(select 1 from public.user_access a where a.user_id=w.id and a.blocked);
  insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Targeted app release published to everyone',p_release);
end $$;

create or replace function public.admin_release_installations(p_release uuid,p_offset integer default 0)
returns table(user_id uuid,display_name text,email text,version_code bigint,version_reported_at timestamptz,last_seen_at timestamptz,updated boolean)
language plpgsql security definer set search_path='' as $$
declare target uuid; required_version bigint;
begin
 perform growth_internal.require_admin();
 select r.target_user_id,r.version_code into target,required_version from public.app_releases r where r.id=p_release;
 if not found then raise exception 'Release unavailable.'; end if;
 return query select u.id,coalesce(u.raw_user_meta_data->>'full_name',''),u.email::text,i.version_code,i.version_reported_at,i.last_seen_at,coalesce(i.version_code>=required_version,false)
 from auth.users u join public.wallets w on w.id=u.id left join public.app_installations i on i.user_id=u.id
 where (target is null or u.id=target or exists(select 1 from growth_internal.app_release_recipients x where x.release_id=p_release and x.user_id=u.id))
 and not exists(select 1 from public.user_access a where a.user_id=u.id and a.blocked)
 order by i.last_seen_at desc nulls last,u.id limit 50 offset greatest(0,least(coalesce(p_offset,0),100000));
end $$;

create function public.admin_release_dashboard() returns table(id uuid,version_name text,version_code bigint,target_user_id uuid,created_at timestamptz,audience_count bigint,updated_count bigint)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select r.id,r.version_name,r.version_code,r.target_user_id,r.created_at,
 count(w.id),count(w.id) filter(where i.version_code>=r.version_code)
 from public.app_releases r left join public.wallets w on (r.target_user_id is null or w.id=r.target_user_id or exists(select 1 from growth_internal.app_release_recipients x where x.release_id=r.id and x.user_id=w.id))
 and not exists(select 1 from public.user_access a where a.user_id=w.id and a.blocked)
 left join public.app_installations i on i.user_id=w.id
 where r.id=(select latest.id from public.app_releases latest order by latest.version_code desc limit 1)
 group by r.id;
end $$;
revoke all on function public.admin_release_dashboard() from public,anon;
grant execute on function public.admin_release_dashboard() to authenticated;

create function public.admin_release_history_search(p_query text default '',p_audience text default 'all',p_from date default null,p_to date default null,p_offset integer default 0)
returns setof public.app_releases language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 if p_audience not in ('all','global','targeted') or length(coalesce(p_query,''))>100 then raise exception 'Invalid filter.'; end if;
 return query select r.* from public.app_releases r
 where (coalesce(p_query,'')='' or position(lower(p_query) in lower(r.version_name))>0 or position(p_query in r.version_code::text)>0)
 and (p_audience='all' or (p_audience='global' and r.target_user_id is null) or (p_audience='targeted' and r.target_user_id is not null))
 and (p_from is null or r.created_at>=p_from::timestamptz) and (p_to is null or r.created_at<(p_to+1)::timestamptz)
 order by r.version_code desc limit 20 offset greatest(0,least(coalesce(p_offset,0),100000));
end $$;
revoke all on function public.admin_release_history_search(text,text,date,date,integer) from public,anon;
grant execute on function public.admin_release_history_search(text,text,date,date,integer) to authenticated;

create function public.admin_release_audit() returns table(event_at timestamptz,actor text,action text,details text)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select events.event_at,coalesce(u.email::text,'Deleted administrator'),events.action,events.details from (
  select r.created_at event_at,r.created_by actor_id,'App release published'::text action,concat(r.version_name,' · build ',r.version_code) details from public.app_releases r
  union all select a.created_at,a.actor_id,a.action,a.details from growth_internal.admin_operations_audit a
  where a.action in ('Referral download link updated','Referral download link removed','Referral download link updated by app release','Targeted app release published to everyone','Release recipient added')
 ) events left join auth.users u on u.id=events.actor_id order by events.event_at desc limit 100;
end $$;
revoke all on function public.admin_release_audit() from public,anon;
grant execute on function public.admin_release_audit() to authenticated;
commit;
