-- Campaigns preserve history separately from the 72-hour user inbox.
begin;
create table growth_internal.notification_languages (
 user_id uuid primary key references auth.users(id) on delete cascade,
 language text not null check (language in ('en','ml','hi','ta','ar'))
);
create table growth_internal.admin_notification_campaigns (
 id uuid primary key default gen_random_uuid(),
 actor_id uuid not null references auth.users(id) on delete cascade,
 request_id uuid not null,
 payload jsonb not null,
 scheduled_at timestamptz not null,
 requested_schedule timestamptz,
 created_at timestamptz not null default now(),
 dispatched_at timestamptz,
 status text not null default 'scheduled' check(status in ('scheduled','sent','cancelled','failed')),
 recipient_count integer,
 unique(actor_id,request_id)
);
create index admin_notification_campaign_due_idx on growth_internal.admin_notification_campaigns(scheduled_at) where status='scheduled';
create table growth_internal.admin_notification_saved (
 id uuid primary key default gen_random_uuid(),
 actor_id uuid not null references auth.users(id) on delete cascade,
 kind text not null check(kind in ('draft','template')),
 name text not null check(length(btrim(name)) between 1 and 80),
 payload jsonb not null check(octet_length(payload::text) <= 30000),
 updated_at timestamptz not null default now()
);
alter table public.notifications add column admin_campaign_id uuid references growth_internal.admin_notification_campaigns(id) on delete set null;
alter table public.notifications add column admin_action text check(admin_action is null or (kind='admin_message' and admin_action in ('tasks','campaigns','wallet','support','updates')));
create table growth_internal.admin_push_outcomes (
 job_id uuid primary key,
 campaign_id uuid not null references growth_internal.admin_notification_campaigns(id) on delete cascade,
 status text not null check(status in ('pending','leased','sent','failed','unavailable'))
);
revoke all on growth_internal.notification_languages,growth_internal.admin_notification_campaigns,growth_internal.admin_notification_saved,growth_internal.admin_push_outcomes from public,anon,authenticated;

create function public.set_notification_language(p_language text) returns void language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_active();
 if p_language is null or p_language not in ('en','ml','hi','ta','ar') then raise exception 'Invalid language.'; end if;
 insert into growth_internal.notification_languages(user_id,language) values(auth.uid(),p_language)
 on conflict(user_id) do update set language=excluded.language;
end $$;
revoke all on function public.set_notification_language(text) from public,anon;
grant execute on function public.set_notification_language(text) to authenticated;

create function growth_internal.record_admin_push_outcome() returns trigger language plpgsql security definer set search_path='' as $$
declare cid uuid;
begin
 if tg_op='INSERT' then
  select admin_campaign_id into cid from public.notifications where id=new.notification_id;
  if cid is not null then insert into growth_internal.admin_push_outcomes values(new.id,cid,new.status); end if;
  return new;
 elsif tg_op='UPDATE' then
  update growth_internal.admin_push_outcomes set status=new.status where job_id=new.id;
  return new;
 else
  update growth_internal.admin_push_outcomes set status=case when status in ('sent','failed') then status else 'unavailable' end where job_id=old.id;
  return old;
 end if;
end $$;
revoke all on function growth_internal.record_admin_push_outcome() from public,anon,authenticated;
create trigger admin_push_outcome after insert or update of status or delete on growth_internal.push_jobs for each row execute function growth_internal.record_admin_push_outcome();

create function growth_internal.dispatch_admin_notification(p_id uuid) returns integer language plpgsql security definer set search_path='' as $$
declare c growth_internal.admin_notification_campaigns%rowtype; n integer;
begin
 select * into c from growth_internal.admin_notification_campaigns where id=p_id for update;
 if not found or c.status<>'scheduled' or c.scheduled_at>now() then return 0; end if;
 if not exists(select 1 from public.admin_members m where m.user_id=c.actor_id and m.role='editor') then
  update growth_internal.admin_notification_campaigns set status='cancelled' where id=c.id;
  return 0;
 end if;
 if c.payload->>'channel'='push' and not exists(
  select 1 from auth.users u join growth_internal.push_tokens t on t.user_id=u.id
  where u.email_confirmed_at is not null and not exists(select 1 from public.user_access a where a.user_id=u.id and a.blocked)
  and case c.payload->>'audience' when 'all' then true when 'active' then u.last_sign_in_at>=now()-interval '30 days'
   when 'new' then u.created_at>=now()-interval '30 days' when 'selected' then u.id::text in (select jsonb_array_elements_text(c.payload->'users')) else false end
 ) then
  update growth_internal.admin_notification_campaigns set status='failed',dispatched_at=now(),recipient_count=0 where id=c.id;
  insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(c.actor_id,'Notification campaign failed',c.id,'No registered push devices');
  return 0;
 end if;
 insert into public.notifications(user_id,kind,title,body,show_in_app,deliver_push,admin_campaign_id,admin_action)
 select u.id,'admin_message',
  coalesce(c.payload->'translations'->coalesce(l.language,'en')->>'title', c.payload->'translations'->'en'->>'title'),
  coalesce(c.payload->'translations'->coalesce(l.language,'en')->>'body', c.payload->'translations'->'en'->>'body'),
  c.payload->>'channel'='in_app',c.payload->>'channel'='push',c.id,nullif(c.payload->>'action','')
 from auth.users u left join growth_internal.notification_languages l on l.user_id=u.id
 where u.email_confirmed_at is not null and not exists(select 1 from public.user_access a where a.user_id=u.id and a.blocked)
 and case c.payload->>'audience'
   when 'all' then true
   when 'active' then u.last_sign_in_at >= now()-interval '30 days'
   when 'new' then u.created_at >= now()-interval '30 days'
   when 'selected' then u.id::text in (select jsonb_array_elements_text(c.payload->'users'))
   else false end;
 get diagnostics n = row_count;
 update growth_internal.admin_notification_campaigns set status='sent',dispatched_at=now(),recipient_count=n where id=c.id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(c.actor_id,'Send notification campaign',c.id,concat('Recipients: ',n));
 return n;
end $$;
revoke all on function growth_internal.dispatch_admin_notification(uuid) from public,anon,authenticated,service_role;

create function growth_internal.dispatch_due_admin_notifications() returns integer language plpgsql security definer set search_path='' as $$
declare r record; n integer:=0;
begin
 for r in select id from growth_internal.admin_notification_campaigns where status='scheduled' and scheduled_at<=now() order by scheduled_at,id for update skip locked limit 25 loop
  perform growth_internal.dispatch_admin_notification(r.id); n:=n+1;
 end loop;
 return n;
end $$;
revoke all on function growth_internal.dispatch_due_admin_notifications() from public,anon,authenticated,service_role;

create function public.admin_notification_audience_stats(p_audience text,p_users jsonb default '[]'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_audience is null or p_audience not in ('all','active','new','selected') or jsonb_typeof(p_users) is distinct from 'array' or jsonb_array_length(p_users)>100 then raise exception 'Invalid audience.'; end if;
 return (select jsonb_build_object('users',count(distinct u.id),'users_with_devices',count(distinct t.user_id),'devices',count(t.id))
 from auth.users u left join growth_internal.push_tokens t on t.user_id=u.id
 where u.email_confirmed_at is not null and not exists(select 1 from public.user_access a where a.user_id=u.id and a.blocked)
 and case p_audience when 'all' then true when 'active' then u.last_sign_in_at>=now()-interval '30 days'
 when 'new' then u.created_at>=now()-interval '30 days' when 'selected' then u.id::text in (select jsonb_array_elements_text(p_users)) else false end);
end $$;
revoke all on function public.admin_notification_audience_stats(text,jsonb) from public,anon;
grant execute on function public.admin_notification_audience_stats(text,jsonb) to authenticated;

create function public.admin_submit_notification_campaign(p_request_id uuid,p_payload jsonb,p_scheduled_at timestamptz default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare old growth_internal.admin_notification_campaigns%rowtype; cid uuid; entry record; v text; n integer; at_time timestamptz; scheduler_active boolean:=false;
begin
 perform growth_internal.require_admin_editor();
 if p_request_id is null or jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>30000 then raise exception 'Invalid notification.'; end if;
 if coalesce(p_payload->>'channel','') not in ('in_app','push') or coalesce(p_payload->>'audience','') not in ('all','active','new','selected') or coalesce(p_payload->>'action','') not in ('','tasks','campaigns','wallet','support','updates') then raise exception 'Invalid notification options.'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text || p_request_id::text, 89322));
 select * into old from growth_internal.admin_notification_campaigns where actor_id=auth.uid() and request_id=p_request_id;
 if found then
  if old.payload<>p_payload or old.requested_schedule is distinct from p_scheduled_at then raise exception 'Request ID already used.'; end if;
  return jsonb_build_object('id',old.id,'status',old.status,'recipients',old.recipient_count);
 end if;
 if p_payload->>'audience'='selected' then
  if jsonb_typeof(p_payload->'users') is distinct from 'array' then raise exception 'Choose users.'; end if;
  if jsonb_array_length(p_payload->'users') not between 1 and 100 then raise exception 'Choose 1–100 users.'; end if;
  for v in select jsonb_array_elements_text(p_payload->'users') loop
   if v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Invalid user.'; end if;
   if not exists(select 1 from auth.users u where u.id=v::uuid and u.email_confirmed_at is not null and not exists(select 1 from public.user_access a where a.user_id=u.id and a.blocked)) then raise exception 'User unavailable.'; end if;
  end loop;
 end if;
 if jsonb_typeof(p_payload->'translations') is distinct from 'object' or not (p_payload->'translations' ? 'en') then raise exception 'English message required.'; end if;
 for entry in select key,value from jsonb_each(p_payload->'translations') loop
  if entry.key not in ('en','ml','hi','ta','ar') or jsonb_typeof(entry.value) is distinct from 'object' or jsonb_typeof(entry.value->'title') is distinct from 'string' or jsonb_typeof(entry.value->'body') is distinct from 'string' or length(btrim(entry.value->>'title')) not between 1 and 80 or length(btrim(entry.value->>'body')) not between 1 and 500 or (entry.value->>'title') ~ '\[[^]]+\]' or (entry.value->>'body') ~ '\[[^]]+\]' then raise exception 'Invalid message translation.'; end if;
 end loop;
 if p_scheduled_at is not null and (p_scheduled_at<=now() or p_scheduled_at>now()+interval '1 year') then raise exception 'Invalid schedule.'; end if;
 if p_scheduled_at is not null then
  if exists(select 1 from pg_catalog.pg_extension where extname='pg_cron') then
   execute 'select exists(select 1 from cron.job where jobname=''freelan-admin-notification-campaigns'' and active)' into scheduler_active;
  end if;
  if not scheduler_active then raise exception 'Scheduling requires the active admin notification pg_cron job.'; end if;
 end if;
 at_time:=coalesce(p_scheduled_at,now());
 insert into growth_internal.admin_notification_campaigns(actor_id,request_id,payload,scheduled_at,requested_schedule) values(auth.uid(),p_request_id,p_payload,at_time,p_scheduled_at) returning id into cid;
 if p_scheduled_at is null then
  n:=growth_internal.dispatch_admin_notification(cid);
  if p_payload->>'channel'='push' and exists(select 1 from growth_internal.admin_notification_campaigns where id=cid and status='failed') then
   raise exception 'No push-enabled devices. Users must sign in and enable push notifications.';
  end if;
 end if;
 return jsonb_build_object('id',cid,'status',case when p_scheduled_at is null then 'sent' else 'scheduled' end,'recipients',n);
end $$;
revoke all on function public.admin_submit_notification_campaign(uuid,jsonb,timestamptz) from public,anon;
grant execute on function public.admin_submit_notification_campaign(uuid,jsonb,timestamptz) to authenticated;

-- Keep earlier worker contracts intact; the new worker reads the optional action.
create function public.claim_push_jobs_v4(p_limit integer default 50)
returns table(job_id uuid,lease_id uuid,token text,kind text,title text,body text,amount integer,source text,action text)
language sql security definer set search_path='' as $$
 select c.job_id,c.lease_id,c.token,c.kind,c.title,c.body,c.amount,c.source,n.admin_action
 from public.claim_push_jobs_v3(p_limit) c
 join growth_internal.push_jobs j on j.id=c.job_id join public.notifications n on n.id=j.notification_id;
$$;
revoke all on function public.claim_push_jobs_v4(integer) from public,anon,authenticated;
grant execute on function public.claim_push_jobs_v4(integer) to service_role;

create function public.admin_cancel_notification_campaign(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 update growth_internal.admin_notification_campaigns set status='cancelled' where id=p_id and status='scheduled';
 if not found then raise exception 'Scheduled notification unavailable.'; end if;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id) values(auth.uid(),'Cancel notification campaign',p_id);
end $$;
revoke all on function public.admin_cancel_notification_campaign(uuid) from public,anon;
grant execute on function public.admin_cancel_notification_campaign(uuid) to authenticated;

create function public.admin_notification_campaign_history() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin();
 return coalesce((select jsonb_agg(to_jsonb(q) || jsonb_build_object('recipient_details',
  case when q.payload->>'audience'='selected' then
   coalesce((select jsonb_agg(jsonb_build_object('id',u.id,'email',u.email,'public_id',i.public_id))
    from auth.users u left join growth_internal.user_identifiers i on i.user_id=u.id
    where u.id::text in (select jsonb_array_elements_text(q.payload->'users'))),'[]'::jsonb)
  else '[]'::jsonb end) order by q.created_at desc) from (
  select c.id,c.created_at,c.scheduled_at,c.dispatched_at,c.status,c.recipient_count,c.payload,
   (select count(*) from growth_internal.admin_push_outcomes o where o.campaign_id=c.id and o.status in ('pending','leased')) as queued,
   (select count(*) from growth_internal.admin_push_outcomes o where o.campaign_id=c.id and o.status='sent') as sent,
   (select count(*) from growth_internal.admin_push_outcomes o where o.campaign_id=c.id and o.status in ('failed','unavailable')) as failed
  from growth_internal.admin_notification_campaigns c
  union all
  select r.request_id,r.created_at,r.created_at,r.created_at,'sent'::text,r.recipient_count,
   jsonb_build_object('channel',case when r.in_app and r.push then 'both' when r.push then 'push' else 'in_app' end,'audience',case when r.target_user is null then 'all' else 'selected' end,'users',case when r.target_user is null then '[]'::jsonb else jsonb_build_array(r.target_user) end,'translations',jsonb_build_object('en',jsonb_build_object('title',r.title,'body',r.body))),
   null::bigint,null::bigint,null::bigint
  from growth_internal.admin_notification_requests r
  order by created_at desc limit 100
 ) q),'[]'::jsonb);
end $$;
revoke all on function public.admin_notification_campaign_history() from public,anon;
grant execute on function public.admin_notification_campaign_history() to authenticated;

create function public.admin_save_notification_item(p_id uuid,p_kind text,p_name text,p_payload jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 perform growth_internal.require_admin_editor();
 if p_kind is null or p_kind not in ('draft','template') or length(btrim(coalesce(p_name,''))) not between 1 and 80 or jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>30000 then raise exception 'Invalid saved item.'; end if;
 if p_id is null then
  insert into growth_internal.admin_notification_saved(actor_id,kind,name,payload) values(auth.uid(),p_kind,btrim(p_name),p_payload) returning id into result;
 else
  update growth_internal.admin_notification_saved set name=btrim(p_name),payload=p_payload,updated_at=now() where id=p_id and actor_id=auth.uid() and kind=p_kind returning id into result;
  if result is null then raise exception 'Saved item unavailable.'; end if;
 end if;
 return result;
end $$;
create function public.admin_notification_saved_items(p_kind text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_kind is null or p_kind not in ('draft','template') then raise exception 'Invalid kind.'; end if;
 return coalesce((select jsonb_agg(row_to_json(q) order by q.updated_at desc) from (select id,name,payload,updated_at from growth_internal.admin_notification_saved where actor_id=auth.uid() and kind=p_kind order by updated_at desc limit 100) q),'[]'::jsonb);
end $$;
create function public.admin_delete_notification_item(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin perform growth_internal.require_admin_editor(); delete from growth_internal.admin_notification_saved where id=p_id and actor_id=auth.uid(); end $$;
revoke all on function public.admin_save_notification_item(uuid,text,text,jsonb),public.admin_notification_saved_items(text),public.admin_delete_notification_item(uuid) from public,anon;
grant execute on function public.admin_save_notification_item(uuid,text,text,jsonb),public.admin_notification_saved_items(text),public.admin_delete_notification_item(uuid) to authenticated;

do $$ begin
 if exists(select 1 from pg_catalog.pg_extension where extname='pg_cron') then
  perform cron.schedule('freelan-admin-notification-campaigns','* * * * *','select growth_internal.dispatch_due_admin_notifications()');
 else
  raise notice 'Enable pg_cron and schedule growth_internal.dispatch_due_admin_notifications() before using scheduled notifications';
 end if;
end $$;
commit;
