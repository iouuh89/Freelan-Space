begin;
lock table public.instagram_accounts in share row exclusive mode;
-- Existing approvals can be moved safely only when the reviewed ownership
-- still matches; never remove an unrelated link created after review.
update growth_internal.instagram_username_reports r set status='expired'
 where r.status='approved' and growth_internal.instagram_links(r.handle)<>'[]'::jsonb
   and r.prior_links<>growth_internal.instagram_links(r.handle);
delete from public.instagram_accounts a
 where exists (select 1 from growth_internal.instagram_username_reports r
    where r.status='approved' and r.handle=lower(a.username));

-- Never silently pick an owner for a pre-existing ambiguous claim.
do $$ begin
 if exists (select 1 from public.instagram_accounts group by lower(username) having count(*)>1)
 then raise exception 'Resolve existing duplicate Instagram usernames before applying this migration.'; end if;
end $$;
create unique index if not exists instagram_accounts_username_unique on public.instagram_accounts(lower(username));
-- Some hosted databases already have this index. Reuse it only when it
-- enforces the exact case-insensitive, global uniqueness rule.
do $$ begin
 if not exists (
   select 1 from pg_index i
   where i.indexrelid=to_regclass('public.instagram_accounts_username_unique')
     and i.indrelid='public.instagram_accounts'::regclass
     and i.indisunique and i.indisvalid and i.indisready and i.indimmediate
     and pg_get_indexdef(i.indexrelid) =
       'CREATE UNIQUE INDEX instagram_accounts_username_unique ON public.instagram_accounts USING btree (lower(username))'
 ) then raise exception 'Unexpected Instagram username uniqueness index definition.'; end if;
end $$;

create or replace function public.admin_decide_instagram_username_report(p_id uuid,p_approve boolean) returns void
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
  perform 1 from public.instagram_accounts where lower(username)=r.handle for update;
  if r.prior_links <> growth_internal.instagram_links(r.handle) or exists (
    select 1 from growth_internal.instagram_username_reports where handle=r.handle and status='approved'
  ) then raise exception 'The username link changed or another report was approved.'; end if;
  delete from public.instagram_accounts where lower(username)=r.handle;
  update growth_internal.instagram_username_reports set status='expired'
   where handle=r.handle and id<>p_id and status='pending';
 end if;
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
begin
 perform growth_internal.require_active();
 if v_username !~ '^[A-Za-z0-9._]{1,30}$' then raise exception 'Invalid Instagram username.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(lower(v_username),0));
 select id into approved_id from growth_internal.instagram_username_reports
  where handle=lower(v_username) and user_id=auth.uid() and status='approved' for update;
 if approved_id is null and exists (
  select 1 from growth_internal.instagram_username_reports where handle=lower(v_username) and status='approved'
 ) then raise exception 'Username already added.' using errcode='23505'; end if;
 insert into public.instagram_accounts(user_id,username) values(auth.uid(),v_username);
 update growth_internal.instagram_username_reports
  set status=case when id=approved_id then 'claimed' else 'expired' end
  where handle=lower(v_username) and status in ('pending','approved');
end $$;

commit;
