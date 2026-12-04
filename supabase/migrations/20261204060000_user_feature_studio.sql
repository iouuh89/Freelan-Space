begin;
-- Cohorts limit interface visibility; they do not replace server-side access controls.
create table growth_internal.user_feature_audience (
 feature_key text primary key references growth_internal.user_feature_settings(key) on delete cascade,
 audience text not null check (audience in ('all','new_30_days'))
);
create table growth_internal.user_feature_changes (
 id bigint generated always as identity primary key,
 feature_key text not null, old_enabled boolean, new_enabled boolean,
 old_audience text, new_audience text, change_kind text not null default 'setting' check(change_kind in ('setting','audience')),
 actor_id uuid references auth.users(id) on delete set null, changed_at timestamptz not null default now(),
 source text not null default 'manual'
);
create index user_feature_changes_key_time on growth_internal.user_feature_changes(feature_key,changed_at desc);
create table growth_internal.user_feature_schedules (
 id uuid primary key default gen_random_uuid(), feature_key text not null references growth_internal.user_feature_settings(key) on delete cascade,
 enabled boolean not null, scheduled_at timestamptz not null,
 actor_id uuid references auth.users(id) on delete set null,
 status text not null default 'pending' check(status in ('pending','applied','cancelled')),
 created_at timestamptz not null default now(), completed_at timestamptz
);
create unique index user_feature_schedule_one_pending on growth_internal.user_feature_schedules(feature_key) where status='pending';
create table growth_internal.user_feature_snapshots (
 id uuid primary key default gen_random_uuid(), name text not null check(length(btrim(name)) between 1 and 80),
 settings jsonb not null, actor_id uuid references auth.users(id) on delete set null, created_at timestamptz not null default now()
);
create table growth_internal.user_feature_usage (
 feature_key text not null references growth_internal.user_feature_settings(key) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade, activity_day date not null,
 primary key(feature_key,user_id,activity_day)
);
create index user_feature_usage_day on growth_internal.user_feature_usage(activity_day);
alter table growth_internal.user_feature_audience enable row level security;
alter table growth_internal.user_feature_changes enable row level security;
alter table growth_internal.user_feature_schedules enable row level security;
alter table growth_internal.user_feature_snapshots enable row level security;
alter table growth_internal.user_feature_usage enable row level security;
revoke all on growth_internal.user_feature_audience,growth_internal.user_feature_changes,growth_internal.user_feature_schedules,growth_internal.user_feature_snapshots,growth_internal.user_feature_usage from public,anon,authenticated,service_role;

create function growth_internal.log_user_feature_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.enabled is distinct from new.enabled then
  insert into growth_internal.user_feature_changes(feature_key,old_enabled,new_enabled,actor_id,source)
  values(new.key,old.enabled,new.enabled,coalesce(auth.uid(),nullif(current_setting('app.feature_change_actor',true),'')::uuid),coalesce(nullif(current_setting('app.feature_change_source',true),''),'manual'));
 end if;
 return new;
end $$;
revoke all on function growth_internal.log_user_feature_change() from public,anon,authenticated;
create trigger user_feature_change_history after update of enabled on growth_internal.user_feature_settings for each row execute function growth_internal.log_user_feature_change();
create function growth_internal.log_user_feature_audience() returns trigger language plpgsql security definer set search_path='' as $$
declare before_value text; after_value text; feature text;
begin
 before_value := case when tg_op='INSERT' then 'all' else old.audience end;
 after_value := case when tg_op='DELETE' then 'all' else new.audience end;
 feature := case when tg_op='DELETE' then old.feature_key else new.feature_key end;
 if before_value is distinct from after_value then
  insert into growth_internal.user_feature_changes(feature_key,old_audience,new_audience,change_kind,actor_id,source)
  values(feature,before_value,after_value,'audience',auth.uid(),coalesce(nullif(current_setting('app.feature_change_source',true),''),'manual'));
 end if;
 return null;
end $$;
revoke all on function growth_internal.log_user_feature_audience() from public,anon,authenticated;
create trigger user_feature_audience_history after insert or update of audience or delete on growth_internal.user_feature_audience for each row execute function growth_internal.log_user_feature_audience();

create or replace function public.user_feature_settings() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 return (select jsonb_object_agg(s.key, s.enabled and (coalesce(a.audience,'all')='all' or exists(select 1 from auth.users u where u.id=auth.uid() and u.created_at>=now()-interval '30 days'))) from growth_internal.user_feature_settings s left join growth_internal.user_feature_audience a on a.feature_key=s.key);
end $$;

-- Existing single-control clients cancel a pending future change for that key.
create or replace function public.admin_set_user_feature(p_key text,p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_enabled is null then raise exception 'Invalid feature setting.'; end if;
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 perform set_config('app.feature_change_source','manual',true);
 update growth_internal.user_feature_settings set enabled=p_enabled where key=p_key;
 if not found then raise exception 'Unknown feature.'; end if;
 update growth_internal.user_feature_schedules set status='cancelled',completed_at=now() where feature_key=p_key and status='pending';
 insert into growth_internal.admin_operations_audit(actor_id,action,details) values(auth.uid(),'User feature setting',jsonb_build_object('key',p_key,'enabled',p_enabled)::text);
end $$;

create function public.admin_bulk_user_features(p_keys text[],p_enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_enabled is null or p_keys is null or cardinality(p_keys)=0 or cardinality(p_keys)>100 or array_position(p_keys,null) is not null or
 (select count(distinct x) from unnest(p_keys) x)<>cardinality(p_keys) or exists(select 1 from unnest(p_keys) x where not exists(select 1 from growth_internal.user_feature_settings s where s.key=x)) then raise exception 'Invalid feature list'; end if;
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 perform set_config('app.feature_change_source','bulk',true);
 update growth_internal.user_feature_settings set enabled=p_enabled where key=any(p_keys);
 update growth_internal.user_feature_schedules set status='cancelled',completed_at=now() where feature_key=any(p_keys) and status='pending';
 insert into growth_internal.admin_operations_audit(actor_id,action,details) values(auth.uid(),'User features bulk update',jsonb_build_object('keys',p_keys,'enabled',p_enabled)::text);
end $$;

create function public.admin_user_feature_history(p_key text default null) returns table(feature_key text,old_enabled boolean,new_enabled boolean,old_audience text,new_audience text,change_kind text,actor_id uuid,changed_at timestamptz,source text)
language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select h.feature_key,h.old_enabled,h.new_enabled,h.old_audience,h.new_audience,h.change_kind,h.actor_id,h.changed_at,h.source from growth_internal.user_feature_changes h where p_key is null or h.feature_key=p_key order by h.id desc limit 100;
end $$;

create function public.admin_user_feature_audiences() returns table(feature_key text,audience text) language plpgsql security definer set search_path='' as $$
begin perform growth_internal.require_admin(); return query select s.key,coalesce(a.audience,'all') from growth_internal.user_feature_settings s left join growth_internal.user_feature_audience a on a.feature_key=s.key; end $$;
create function public.admin_set_user_feature_audience(p_key text,p_audience text) returns void language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_key is null or p_key not in ('task_search','guided_task','screenshot_editing','notification_filters','saved_filters','campaign_copy','resubmit_help','submission_waiting','offline_view') or p_audience is null or p_audience not in ('all','new_30_days') then raise exception 'Audience unavailable for this feature'; end if;
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 perform set_config('app.feature_change_source','manual',true);
 insert into growth_internal.user_feature_audience(feature_key,audience) values(p_key,p_audience) on conflict(feature_key) do update set audience=excluded.audience;
 insert into growth_internal.admin_operations_audit(actor_id,action,details) values(auth.uid(),'User feature audience',jsonb_build_object('key',p_key,'audience',p_audience)::text);
end $$;

create function public.admin_save_user_feature_snapshot(p_name text) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 perform growth_internal.require_admin_editor();
 if p_name is null or length(btrim(p_name)) not between 1 and 80 then raise exception 'Invalid snapshot name'; end if;
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 if (select count(*) from growth_internal.user_feature_snapshots)>=20 then raise exception 'Snapshot limit reached'; end if;
 insert into growth_internal.user_feature_snapshots(name,settings,actor_id)
 select btrim(p_name),jsonb_build_object('features', (select jsonb_object_agg(key,enabled) from growth_internal.user_feature_settings),
   'audiences', coalesce((select jsonb_object_agg(feature_key,audience) from growth_internal.user_feature_audience),'{}'::jsonb)),auth.uid() returning id into result;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'User feature snapshot saved',result);
 return result;
end $$;
create function public.admin_user_feature_snapshots() returns table(id uuid,name text,created_at timestamptz) language plpgsql security definer set search_path='' as $$
begin perform growth_internal.require_admin(); return query select s.id,s.name,s.created_at from growth_internal.user_feature_snapshots s order by s.created_at desc; end $$;
create function public.admin_restore_user_feature_snapshot(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare snapshot jsonb;
begin
 perform growth_internal.require_admin_editor();
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 select settings into snapshot from growth_internal.user_feature_snapshots where id=p_id;
 if snapshot is null or jsonb_typeof(snapshot->'features') is distinct from 'object' or jsonb_typeof(snapshot->'audiences') is distinct from 'object' or
   exists(select 1 from jsonb_each(snapshot->'features') e where jsonb_typeof(e.value)<>'boolean' or not exists(select 1 from growth_internal.user_feature_settings s where s.key=e.key)) or
   exists(select 1 from jsonb_each(snapshot->'audiences') e where e.key not in ('task_search','guided_task','screenshot_editing','notification_filters','saved_filters','campaign_copy','resubmit_help','submission_waiting','offline_view') or jsonb_typeof(e.value)<>'string' or e.value #>> '{}' not in ('all','new_30_days') or not (snapshot->'features' ? e.key)) then raise exception 'Invalid snapshot'; end if;
 perform set_config('app.feature_change_source','snapshot',true);
 update growth_internal.user_feature_settings s set enabled=(snapshot->'features'->>s.key)::boolean where snapshot->'features' ? s.key;
 delete from growth_internal.user_feature_audience a where snapshot->'features' ? a.feature_key and not (snapshot->'audiences' ? a.feature_key);
 insert into growth_internal.user_feature_audience(feature_key,audience) select e.key,e.value #>> '{}' from jsonb_each(snapshot->'audiences') e
 on conflict(feature_key) do update set audience=excluded.audience;
 update growth_internal.user_feature_schedules set status='cancelled',completed_at=now() where status='pending' and snapshot->'features' ? feature_key;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'User feature snapshot restored',p_id);
end $$;
create function public.admin_delete_user_feature_snapshot(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin perform growth_internal.require_admin_editor(); delete from growth_internal.user_feature_snapshots where id=p_id; if not found then raise exception 'Snapshot not found'; end if; insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'User feature snapshot deleted',p_id); end $$;

create function growth_internal.user_feature_scheduler_ready() returns boolean language plpgsql security definer set search_path='' as $$
declare active boolean := false;
begin
 if exists(select 1 from pg_catalog.pg_extension where extname='pg_cron') then execute 'select exists(select 1 from cron.job where jobname=''freelan-user-feature-schedules'' and active)' into active; end if;
 return active;
end $$;
create function public.admin_user_feature_schedules() returns table(id uuid,feature_key text,enabled boolean,scheduled_at timestamptz,status text,scheduler_ready boolean) language plpgsql security definer set search_path='' as $$
begin perform growth_internal.require_admin(); return query select s.id,s.feature_key,s.enabled,s.scheduled_at,s.status,growth_internal.user_feature_scheduler_ready() from growth_internal.user_feature_schedules s where s.status='pending' order by s.scheduled_at; end $$;
create function public.admin_schedule_user_feature(p_key text,p_enabled boolean,p_at timestamptz) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 perform growth_internal.require_admin_editor();
 if p_key is null or p_enabled is null or p_at is null or p_at<=now() or p_at>now()+interval '366 days' or not exists(select 1 from growth_internal.user_feature_settings where key=p_key) then raise exception 'Invalid schedule'; end if;
 if not growth_internal.user_feature_scheduler_ready() then raise exception 'Feature scheduler is not configured'; end if;
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 update growth_internal.user_feature_schedules set status='cancelled',completed_at=now() where feature_key=p_key and status='pending';
 insert into growth_internal.user_feature_schedules(feature_key,enabled,scheduled_at,actor_id) values(p_key,p_enabled,p_at,auth.uid()) returning id into result;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(auth.uid(),'User feature change scheduled',result,jsonb_build_object('key',p_key,'enabled',p_enabled,'at',p_at)::text);
 return result;
end $$;
create function public.admin_cancel_user_feature_schedule(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin perform growth_internal.require_admin_editor(); perform pg_advisory_xact_lock(hashtext('user_feature_studio')); update growth_internal.user_feature_schedules set status='cancelled',completed_at=now() where id=p_id and status='pending'; if not found then raise exception 'Schedule not found'; end if; insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'User feature schedule cancelled',p_id); end $$;
create function growth_internal.dispatch_due_user_features() returns integer language plpgsql security definer set search_path='' as $$
declare s growth_internal.user_feature_schedules%rowtype; n integer:=0;
begin
 perform pg_advisory_xact_lock(hashtext('user_feature_studio'));
 for s in select * from growth_internal.user_feature_schedules where status='pending' and scheduled_at<=now() order by scheduled_at,id for update loop
  if exists(select 1 from public.admin_members m where m.user_id=s.actor_id and m.role='editor') then
   perform set_config('app.feature_change_source','scheduled',true);
   perform set_config('app.feature_change_actor',s.actor_id::text,true);
   update growth_internal.user_feature_settings set enabled=s.enabled where key=s.feature_key;
   update growth_internal.user_feature_schedules set status='applied',completed_at=now() where id=s.id;
   insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(s.actor_id,'User feature schedule applied',s.id,s.feature_key);
   n:=n+1;
  else update growth_internal.user_feature_schedules set status='cancelled',completed_at=now() where id=s.id; end if;
 end loop;
 return n;
end $$;
revoke all on function growth_internal.user_feature_scheduler_ready(),growth_internal.dispatch_due_user_features() from public,anon,authenticated,service_role;

-- Explicitly instrumented app interactions only, never flag reads.
create function public.record_user_feature_usage(p_key text) returns void language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 if p_key is null or p_key not in ('coin_summary','campaign_insights','daily_bonus','achievement_badges','coin_goal','submission_appeals','weekly_challenges','notification_controls','guided_task','campaign_drafts','support_reference','wallet_statement','bonus_coupons','quiet_hours','device_sessions','spending_insights','saved_task_notes','task_instructions','preferred_task_alerts','report_tracking','monthly_coin_insights','saved_task_reminders','campaign_progress_alerts','low_balance_alerts','editable_help') then raise exception 'Unsupported feature'; end if;
 if not coalesce((public.user_feature_settings()->>p_key)::boolean,false) then return; end if;
 delete from growth_internal.user_feature_usage where activity_day < (now() at time zone 'UTC')::date-29;
 insert into growth_internal.user_feature_usage(feature_key,user_id,activity_day) values(p_key,auth.uid(),(now() at time zone 'UTC')::date) on conflict do nothing;
end $$;
create function public.admin_user_feature_usage() returns table(feature_key text,users bigint,tracked boolean) language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return query select s.key,count(distinct u.user_id), s.key in ('coin_summary','campaign_insights','daily_bonus','achievement_badges','coin_goal','submission_appeals','weekly_challenges','notification_controls','guided_task','campaign_drafts','support_reference','wallet_statement','bonus_coupons','quiet_hours','device_sessions','spending_insights','saved_task_notes','task_instructions','preferred_task_alerts','report_tracking','monthly_coin_insights','saved_task_reminders','campaign_progress_alerts','low_balance_alerts','editable_help') from growth_internal.user_feature_settings s left join growth_internal.user_feature_usage u on u.feature_key=s.key and u.activity_day >= (now() at time zone 'UTC')::date-29 group by s.key order by s.key;
end $$;
revoke all on function public.admin_bulk_user_features(text[],boolean),public.admin_user_feature_history(text),public.admin_user_feature_audiences(),public.admin_set_user_feature_audience(text,text),public.admin_save_user_feature_snapshot(text),public.admin_user_feature_snapshots(),public.admin_restore_user_feature_snapshot(uuid),public.admin_delete_user_feature_snapshot(uuid),public.admin_user_feature_schedules(),public.admin_schedule_user_feature(text,boolean,timestamptz),public.admin_cancel_user_feature_schedule(uuid),public.record_user_feature_usage(text),public.admin_user_feature_usage() from public,anon;
grant execute on function public.admin_bulk_user_features(text[],boolean),public.admin_user_feature_history(text),public.admin_user_feature_audiences(),public.admin_set_user_feature_audience(text,text),public.admin_save_user_feature_snapshot(text),public.admin_user_feature_snapshots(),public.admin_restore_user_feature_snapshot(uuid),public.admin_delete_user_feature_snapshot(uuid),public.admin_user_feature_schedules(),public.admin_schedule_user_feature(text,boolean,timestamptz),public.admin_cancel_user_feature_schedule(uuid),public.record_user_feature_usage(text),public.admin_user_feature_usage() to authenticated;
commit;
