-- Administrators can choose whether MFA is required for their own access.
-- Existing accounts remain protected until they explicitly change the setting.
begin;
create table growth_internal.admin_mfa_preferences (
  user_id uuid primary key references public.admin_members(user_id) on delete cascade,
  required boolean not null default true
);
alter table growth_internal.admin_mfa_preferences enable row level security;
revoke all on growth_internal.admin_mfa_preferences from public, anon, authenticated;

create function public.admin_mfa_required() returns boolean
language plpgsql security definer set search_path='' as $$
begin
  perform growth_internal.require_active();
  if not exists(select 1 from public.admin_members where user_id=auth.uid()) then
    raise exception 'Administrator access required.' using errcode='P0001';
  end if;
  return coalesce((select required from growth_internal.admin_mfa_preferences where user_id=auth.uid()), true);
end $$;

create or replace function growth_internal.require_admin() returns void
language plpgsql security definer set search_path='' as $$
begin
  if public.admin_mfa_required() and (
    coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' or not exists(
      select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'
    )
  ) then
    raise exception 'Enroll and verify administrator MFA.' using errcode='P0001';
  end if;
end $$;

-- Authenticated MFA is required for both transitions, even when MFA is off.
create function public.admin_set_mfa_required(p_required boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform public.admin_mfa_required();
  if p_required is null then raise exception 'Invalid setting.'; end if;
  if coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' or not exists(
    select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'
  ) then
    raise exception 'Verify administrator MFA before changing this setting.' using errcode='P0001';
  end if;
  insert into growth_internal.admin_mfa_preferences(user_id, required)
  values(auth.uid(), p_required)
  on conflict (user_id) do update set required=excluded.required;
  insert into growth_internal.admin_operations_audit(actor_id,action,details)
  values(auth.uid(), 'Administrator MFA requirement', case when p_required then 'enabled' else 'disabled' end);
end $$;

create or replace function public.app_release_admin() returns boolean
language sql stable security definer set search_path='' as $$
 select public.admin_is_admin() and (
   coalesce((select required from growth_internal.admin_mfa_preferences where user_id=auth.uid()),true) = false
   or (coalesce(auth.jwt()->>'aal','aal1')='aal2'
       and exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified'))
 );
$$;
revoke all on function public.admin_mfa_required(), public.admin_set_mfa_required(boolean) from public, anon;
grant execute on function public.admin_mfa_required(), public.admin_set_mfa_required(boolean) to authenticated;
commit;
