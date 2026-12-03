-- Advanced options are additive; older payloads retain the original audience rules.
begin;
create function growth_internal.validate_notification_options(p jsonb) returns void language plpgsql security definer set search_path='' as $$
declare f jsonb:=coalesce(p->'filters','{}'::jsonb); v text; entry record;
begin
 if jsonb_typeof(f) is distinct from 'object' then raise exception 'Invalid filters.'; end if;
 if coalesce(f->>'language','any') not in ('any','en','ml','hi','ta','ar') then raise exception 'Invalid language filter.'; end if;
 if f ? 'push_enabled' and jsonb_typeof(f->'push_enabled') <> 'boolean' then raise exception 'Invalid device filter.'; end if;
 foreach v in array array['active_days','joined_days','daily_limit'] loop
  if f ? v and (jsonb_typeof(f->v) <> 'number' or (f->>v) !~ '^[0-9]{1,3}$' or (f->>v)::integer > case when v='daily_limit' then 20 else 365 end) then raise exception 'Invalid numeric filter.'; end if;
 end loop;
 if f ? 'exclude' then
  if jsonb_typeof(f->'exclude') <> 'array' or jsonb_array_length(f->'exclude')>100 then raise exception 'Invalid exclusions.'; end if;
  for v in select jsonb_array_elements_text(f->'exclude') loop
   if v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Invalid exclusion.'; end if;
  end loop;
 end if;
 if p ? 'recurrence' and p->>'recurrence' is not null then
  if p->>'recurrence' not in ('daily','weekly') or p->>'repeat_until' is null then raise exception 'Invalid recurrence.'; end if;
  begin
   if (p->>'repeat_until')::timestamptz <= now() or (p->>'repeat_until')::timestamptz > now()+interval '1 year' then raise exception 'Invalid recurrence end.'; end if;
  exception when invalid_datetime_format or datetime_field_overflow then raise exception 'Invalid recurrence end.'; end;
 end if;
 if p ? 'image_path' and p->>'image_path' is not null then
  v:=p->>'image_path';
  if v !~ '^[a-f0-9-]{36}\.(png|jpg)$' or not exists(select 1 from storage.objects where bucket_id='notification-images' and name=v) then raise exception 'Invalid notification image.'; end if;
 end if;
 if p ? 'action_target' and p->>'action_target' is not null then
  v:=p->>'action_target';
  if coalesce(p->>'action','') not in ('tasks','campaigns') or v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Invalid destination.'; end if;
  if not exists(select 1 from public.campaigns where id=v::uuid) then raise exception 'Destination unavailable.'; end if;
 end if;
 for entry in select key,value from jsonb_each(coalesce(p->'translations','{}'::jsonb)) loop
  if regexp_replace(entry.value->>'title','\{\{name\}\}','','g') ~ '\{\{|\}\}' or regexp_replace(entry.value->>'body','\{\{name\}\}','','g') ~ '\{\{|\}\}' then raise exception 'Invalid personalization token.'; end if;
 end loop;
end $$;
revoke all on function growth_internal.validate_notification_options(jsonb) from public,anon,authenticated;

create function growth_internal.notification_recipients(p jsonb)
returns table(id uuid,display_name text,language text) language sql stable security definer set search_path='' as $$
 select u.id, coalesce(nullif(left(btrim(u.raw_user_meta_data->>'full_name'),50),''),'there'), coalesce(l.language,'en')
 from auth.users u left join growth_internal.notification_languages l on l.user_id=u.id
 where u.email_confirmed_at is not null and not exists(select 1 from public.user_access a where a.user_id=u.id and a.blocked)
 and case p->>'audience' when 'all' then true when 'active' then u.last_sign_in_at>=now()-interval '30 days' when 'new' then u.created_at>=now()-interval '30 days' when 'selected' then u.id::text in (select jsonb_array_elements_text(p->'users')) else false end
 and (coalesce(p->'filters'->>'language','any')='any' or coalesce(l.language,'en')=p->'filters'->>'language')
 and (not coalesce((p->'filters'->>'push_enabled')::boolean,false) or exists(select 1 from growth_internal.push_tokens t where t.user_id=u.id))
 and (coalesce((p->'filters'->>'active_days')::integer,0)=0 or u.last_sign_in_at>=now()-make_interval(days=>(p->'filters'->>'active_days')::integer))
 and (coalesce((p->'filters'->>'joined_days')::integer,0)=0 or u.created_at>=now()-make_interval(days=>(p->'filters'->>'joined_days')::integer))
 and not exists(select 1 from jsonb_array_elements_text(coalesce(p->'filters'->'exclude','[]'::jsonb)) x where x=u.id::text)
 and (coalesce((p->'filters'->>'daily_limit')::integer,0)=0 or (select count(*) from public.notifications n where n.user_id=u.id and n.kind='admin_message' and n.created_at >= date_trunc('day',now() at time zone 'UTC') at time zone 'UTC') < (p->'filters'->>'daily_limit')::integer)
$$;
revoke all on function growth_internal.notification_recipients(jsonb) from public,anon,authenticated;

create function public.admin_notification_audience_stats_v2(p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_payload is null or p_payload->>'audience' not in ('all','active','new','selected') then raise exception 'Invalid audience.'; end if;
 perform growth_internal.validate_notification_options(p_payload);
 return (select jsonb_build_object('users',count(distinct u.id),'users_with_devices',count(distinct t.user_id),'devices',count(t.id)) from growth_internal.notification_recipients(p_payload) u left join growth_internal.push_tokens t on t.user_id=u.id);
end $$;
revoke all on function public.admin_notification_audience_stats_v2(jsonb) from public,anon;
grant execute on function public.admin_notification_audience_stats_v2(jsonb) to authenticated;

alter function public.admin_submit_notification_campaign(uuid,jsonb,timestamptz) rename to admin_submit_notification_campaign_v1;
revoke all on function public.admin_submit_notification_campaign_v1(uuid,jsonb,timestamptz) from public,anon,authenticated;
create function public.admin_submit_notification_campaign(p_request_id uuid,p_payload jsonb,p_scheduled_at timestamptz default null) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 -- Replay accepted requests before time-sensitive validation, preserving retries.
 if p_request_id is not null then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(auth.uid()::text || p_request_id::text, 89322));
  if exists(select 1 from growth_internal.admin_notification_campaigns where actor_id=auth.uid() and request_id=p_request_id) then
   return public.admin_submit_notification_campaign_v1(p_request_id,p_payload,p_scheduled_at);
  end if;
 end if;
 perform growth_internal.validate_notification_options(p_payload);
 if p_payload->>'recurrence' is not null and (p_scheduled_at is null or (p_payload->>'repeat_until')::timestamptz < p_scheduled_at) then raise exception 'A recurring message needs a future schedule and end date.'; end if;
 return public.admin_submit_notification_campaign_v1(p_request_id,p_payload,p_scheduled_at);
end $$;
revoke all on function public.admin_submit_notification_campaign(uuid,jsonb,timestamptz) from public,anon;
grant execute on function public.admin_submit_notification_campaign(uuid,jsonb,timestamptz) to authenticated;

create or replace function growth_internal.dispatch_admin_notification(p_id uuid) returns integer language plpgsql security definer set search_path='' as $$
declare c growth_internal.admin_notification_campaigns%rowtype; n integer;
begin
 -- Serializing dispatches makes per-user daily caps reliable under concurrency.
 perform pg_catalog.pg_advisory_xact_lock(73102194);
 select * into c from growth_internal.admin_notification_campaigns where id=p_id for update;
 if not found or c.status<>'scheduled' or c.scheduled_at>now() then return 0; end if;
 if not exists(select 1 from public.admin_members m where m.user_id=c.actor_id and m.role='editor') then
  update growth_internal.admin_notification_campaigns set status='cancelled' where id=c.id; return 0;
 end if;
 if c.payload->>'channel'='push' and not exists(select 1 from growth_internal.notification_recipients(c.payload) u join growth_internal.push_tokens t on t.user_id=u.id) then
  update growth_internal.admin_notification_campaigns set status='failed',dispatched_at=now(),recipient_count=0 where id=c.id;
  insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(c.actor_id,'Notification campaign failed',c.id,'No registered push devices'); return 0;
 end if;
 insert into public.notifications(user_id,kind,title,body,show_in_app,deliver_push,admin_campaign_id,admin_action,admin_image_path,admin_action_target)
 select u.id,'admin_message',
  left(replace(coalesce(c.payload->'translations'->u.language->>'title', c.payload->'translations'->'en'->>'title'),'{{name}}',u.display_name),80),
  left(replace(coalesce(c.payload->'translations'->u.language->>'body', c.payload->'translations'->'en'->>'body'),'{{name}}',u.display_name),500),
  c.payload->>'channel'='in_app',c.payload->>'channel'='push',c.id,nullif(c.payload->>'action',''),nullif(c.payload->>'image_path',''),case when exists(select 1 from public.campaigns target where target.id::text=c.payload->>'action_target') then (c.payload->>'action_target')::uuid else null end
 from growth_internal.notification_recipients(c.payload) u;
 get diagnostics n = row_count;
 update growth_internal.admin_notification_campaigns set status='sent',dispatched_at=now(),recipient_count=n where id=c.id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(c.actor_id,'Send notification campaign',c.id,concat('Recipients: ',n));
 return n;
end $$;
commit;
