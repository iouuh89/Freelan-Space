begin;
alter table growth_internal.admin_notification_campaigns add column replaced_by uuid references growth_internal.admin_notification_campaigns(id) on delete set null;

-- At most one future occurrence is created in the same transaction as dispatch.
create function growth_internal.schedule_next_admin_notification() returns trigger language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare next_time timestamptz; step interval; until_time timestamptz;
begin
 if old.status<>'scheduled' or new.status not in ('sent','failed') or new.payload->>'recurrence' is null then return new; end if;
 step:=case new.payload->>'recurrence' when 'daily' then interval '1 day' when 'weekly' then interval '7 days' else null end;
 if step is null then return new; end if;
 until_time:=(new.payload->>'repeat_until')::timestamptz;
 next_time:=new.scheduled_at+step;
 while next_time<=now() loop next_time:=next_time+step; end loop;
 if next_time<=until_time then
  insert into growth_internal.admin_notification_campaigns(actor_id,request_id,payload,scheduled_at,requested_schedule)
  values(new.actor_id,gen_random_uuid(),new.payload,next_time,next_time);
 end if;
 return new;
end $$;
revoke all on function growth_internal.schedule_next_admin_notification() from public,anon,authenticated;
create trigger admin_notification_next after update of status on growth_internal.admin_notification_campaigns for each row execute function growth_internal.schedule_next_admin_notification();

-- Replacement preserves the original request ID and is atomic with cancellation.
create function public.admin_replace_scheduled_notification(p_id uuid,p_request_id uuid,p_payload jsonb,p_scheduled_at timestamptz) returns jsonb language plpgsql security definer set search_path='' as $$
declare previous growth_internal.admin_notification_campaigns%rowtype; replacement growth_internal.admin_notification_campaigns%rowtype; result jsonb;
begin
 perform growth_internal.require_admin_editor();
 select * into previous from growth_internal.admin_notification_campaigns where id=p_id for update;
 if not found then raise exception 'Scheduled notification unavailable.'; end if;
 if previous.status='cancelled' and previous.replaced_by is not null then
  select * into replacement from growth_internal.admin_notification_campaigns where id=previous.replaced_by;
  if replacement.actor_id=auth.uid() and replacement.request_id=p_request_id and replacement.payload=p_payload and replacement.requested_schedule is not distinct from p_scheduled_at then
   return jsonb_build_object('id',replacement.id,'status',replacement.status,'recipients',replacement.recipient_count);
  end if;
  raise exception 'Scheduled notification has already changed.';
 end if;
 if previous.status<>'scheduled' or p_scheduled_at is null then raise exception 'Scheduled notification unavailable.'; end if;
 result:=public.admin_submit_notification_campaign(p_request_id,p_payload,p_scheduled_at);
 update growth_internal.admin_notification_campaigns set status='cancelled',replaced_by=(result->>'id')::uuid where id=p_id;
 insert into growth_internal.admin_operations_audit(actor_id,action,subject_id,details) values(auth.uid(),'Edit scheduled notification',p_id,concat('Replacement: ',result->>'id'));
 return result;
end $$;
revoke all on function public.admin_replace_scheduled_notification(uuid,uuid,jsonb,timestamptz) from public,anon;
grant execute on function public.admin_replace_scheduled_notification(uuid,uuid,jsonb,timestamptz) to authenticated;
commit;
