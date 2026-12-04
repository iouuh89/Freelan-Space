begin;

create table growth_internal.instagram_username_reports (
 id uuid primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 handle text not null check (handle ~ '^[a-z0-9._]{1,30}$'),
 prior_links jsonb not null,
 status text not null default 'pending' check (status in ('pending','approved','rejected','claimed','expired')),
 created_at timestamptz not null default now(),
 reviewed_at timestamptz,
 reviewed_by uuid references auth.users(id) on delete set null
);
alter table growth_internal.instagram_username_reports enable row level security;
revoke all on growth_internal.instagram_username_reports from public, anon, authenticated;
create unique index instagram_report_active_user on growth_internal.instagram_username_reports(user_id,handle)
 where status in ('pending','approved');
create unique index instagram_report_approved_handle on growth_internal.instagram_username_reports(handle)
 where status='approved';
create index instagram_report_queue on growth_internal.instagram_username_reports(created_at) where status='pending';

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values ('instagram-report-proof','instagram-report-proof',false,20971520,array['image/png','image/jpeg','video/mp4']);

create function growth_internal.instagram_links(p_handle text) returns jsonb
language sql stable set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_array(a.user_id,a.created_at) order by a.user_id), '[]'::jsonb)
 from public.instagram_accounts a where lower(a.username)=p_handle;
$$;
revoke all on function growth_internal.instagram_links(text) from public, anon, authenticated;

create function public.instagram_report_storage_access(p_name text, p_action text) returns boolean
language plpgsql security definer set search_path='' as $$
declare parts text[] := string_to_array(p_name,'/'); proof_id uuid;
begin
 if not coalesce(p_name ~ '^[0-9a-f-]{36}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/(screenshot\.(png|jpg)|recording\.mp4)$',false) then
  return false;
 end if;
 proof_id := parts[2]::uuid;
 if p_action in ('upload','cleanup','inspect') then
  if not coalesce(public.account_access_allowed() and parts[1]=auth.uid()::text,false) then return false; end if;
  if p_action<>'inspect' then perform pg_advisory_xact_lock(hashtextextended(proof_id::text,1)); end if;
  return not exists (
   select 1 from growth_internal.instagram_username_reports r where r.id=proof_id
  );
 end if;
 if p_action='review' and exists (
  select 1 from growth_internal.instagram_username_reports r
   where r.id=proof_id and r.user_id::text=parts[1] and r.status='pending'
 ) then
  begin
   perform growth_internal.require_admin();
   return true;
  exception when raise_exception then return false;
  end;
 end if;
 return false;
end $$;

create policy instagram_report_upload on storage.objects for insert to authenticated
 with check (bucket_id='instagram-report-proof' and public.instagram_report_storage_access(name,'upload'));
create policy instagram_report_read on storage.objects for select to authenticated
 using (bucket_id='instagram-report-proof' and (public.instagram_report_storage_access(name,'inspect') or public.instagram_report_storage_access(name,'review')));
create policy instagram_report_cleanup on storage.objects for delete to authenticated
 using (bucket_id='instagram-report-proof' and public.instagram_report_storage_access(name,'cleanup'));

create function public.submit_instagram_username_report(p_id uuid,p_username text) returns void
language plpgsql security definer set search_path='' as $$
declare
 handle_key text := lower(regexp_replace(trim(coalesce(p_username,'')), '^@', ''));
 links jsonb;
 prefix text := auth.uid()::text || '/' || p_id::text || '/';
begin
 perform growth_internal.require_active();
 if p_id is null or handle_key !~ '^[a-z0-9._]{1,30}$' then raise exception 'Enter a valid Instagram username.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_id::text,1));
 perform pg_advisory_xact_lock(hashtextextended(handle_key,0));
 links := growth_internal.instagram_links(handle_key);
 if links='[]'::jsonb or exists (
  select 1 from public.instagram_accounts where lower(username)=handle_key and user_id=auth.uid()
 ) then raise exception 'This username is not linked to another account.'; end if;
 update growth_internal.instagram_username_reports set status='expired'
  where handle=handle_key and status='approved' and prior_links<>links;
 if exists (select 1 from growth_internal.instagram_username_reports
   where user_id=auth.uid() and handle=handle_key and status in ('pending','approved'))
 then raise exception 'You already have an active report for this username.'; end if;
 perform 1 from storage.objects
  where bucket_id='instagram-report-proof' and name in (prefix||'screenshot.jpg',prefix||'screenshot.png',prefix||'recording.mp4')
  order by name for share;
 if (select count(*) from storage.objects where bucket_id='instagram-report-proof'
    and name in (prefix||'screenshot.jpg',prefix||'screenshot.png')) <> 1
  or not exists(select 1 from storage.objects where bucket_id='instagram-report-proof'
    and ((name=prefix||'screenshot.jpg' and metadata->>'mimetype'='image/jpeg')
     or (name=prefix||'screenshot.png' and metadata->>'mimetype'='image/png'))
    and (metadata->>'size')::bigint between 1 and 5242880)
  or not exists(select 1 from storage.objects where bucket_id='instagram-report-proof'
    and name=prefix||'recording.mp4' and metadata->>'mimetype'='video/mp4'
    and (metadata->>'size')::bigint between 1 and 20971520)
 then raise exception 'Upload both the screenshot and the screen recording.'; end if;
 insert into growth_internal.instagram_username_reports(id,user_id,handle,prior_links)
  values(p_id,auth.uid(),handle_key,links);
end $$;

create function public.my_instagram_username_reports() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 return coalesce((select jsonb_agg(to_jsonb(r)) from (
  select handle,status,created_at from growth_internal.instagram_username_reports
   where user_id=auth.uid() order by created_at desc limit 30
 ) r),'[]'::jsonb);
end $$;

create function public.admin_instagram_username_reports() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return coalesce((select jsonb_agg(to_jsonb(r)) from (
  select r.id, r.handle, r.created_at, u.email, r.user_id,
   (select name from storage.objects where bucket_id='instagram-report-proof'
    and name in (r.user_id||'/'||r.id||'/screenshot.jpg',r.user_id||'/'||r.id||'/screenshot.png') order by name limit 1) as screenshot
   from growth_internal.instagram_username_reports r join auth.users u on u.id=r.user_id
   where r.status='pending' order by r.created_at limit 100
 ) r),'[]'::jsonb);
end $$;

create function public.admin_decide_instagram_username_report(p_id uuid,p_approve boolean) returns void
language plpgsql security definer set search_path='' as $$
declare r growth_internal.instagram_username_reports;
begin
 perform growth_internal.require_admin_editor();
 if p_approve is null then raise exception 'Invalid decision.'; end if;
 select * into r from growth_internal.instagram_username_reports where id=p_id;
 if not found then raise exception 'Report unavailable.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(r.handle,0));
 select * into r from growth_internal.instagram_username_reports where id=p_id for update;
 if not found or r.status<>'pending' then raise exception 'Report unavailable.'; end if;
 if p_approve and r.user_id=auth.uid() then raise exception 'Another administrator must approve your report.'; end if;
 if p_approve then
  update growth_internal.instagram_username_reports set status='expired'
   where handle=r.handle and status='approved' and prior_links<>growth_internal.instagram_links(r.handle);
 end if;
 if p_approve and (r.prior_links <> growth_internal.instagram_links(r.handle) or exists (
   select 1 from growth_internal.instagram_username_reports where handle=r.handle and status='approved'
 )) then raise exception 'The username link changed or another report was approved.'; end if;
 update growth_internal.instagram_username_reports
  set status=case when p_approve then 'approved' else 'rejected' end,
      reviewed_by=auth.uid(), reviewed_at=now() where id=p_id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id)
  values(auth.uid(),case when p_approve then 'Instagram username report approved' else 'Instagram username report rejected' end,p_id);
end $$;

create or replace function public.add_instagram_account(p_username text) returns void
language plpgsql security definer set search_path='' as $$
declare v_username text := regexp_replace(trim(coalesce(p_username,'')), '^@', '');
        approved_id uuid;
        links jsonb;
begin
 perform growth_internal.require_active();
 if v_username !~ '^[A-Za-z0-9._]{1,30}$' then raise exception 'Invalid Instagram username.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(lower(v_username),0));
 -- Lock current links before checking the approved snapshot (account deletion may remove a link).
 perform 1 from public.instagram_accounts where lower(username)=lower(v_username) for update;
 links := growth_internal.instagram_links(lower(v_username));
 select id into approved_id from growth_internal.instagram_username_reports
  where handle=lower(v_username) and user_id=auth.uid() and status='approved'
   and (prior_links=links or links='[]'::jsonb) for update;
 if approved_id is null and (links<>'[]'::jsonb or exists (
  select 1 from growth_internal.instagram_username_reports where handle=lower(v_username) and status='approved'
 )) then raise exception 'Username already added.' using errcode='23505'; end if;
 if links<>'[]'::jsonb then
  delete from public.instagram_accounts where lower(username)=lower(v_username);
 end if;
 insert into public.instagram_accounts(user_id,username) values(auth.uid(),v_username);
 update growth_internal.instagram_username_reports
  set status=case when id=approved_id then 'claimed' else 'expired' end
  where handle=lower(v_username) and status in ('pending','approved');
end $$;

revoke all on function public.instagram_report_storage_access(text,text),
 public.submit_instagram_username_report(uuid,text),public.my_instagram_username_reports(),
 public.admin_instagram_username_reports(),public.admin_decide_instagram_username_report(uuid,boolean) from public,anon;
grant execute on function public.instagram_report_storage_access(text,text),
 public.submit_instagram_username_report(uuid,text),public.my_instagram_username_reports(),
 public.admin_instagram_username_reports(),public.admin_decide_instagram_username_report(uuid,boolean) to authenticated;
commit;
