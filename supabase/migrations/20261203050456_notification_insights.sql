-- Add engagement metrics and shared templates without changing inbox retention.
begin;
alter table growth_internal.admin_notification_saved add column shared boolean not null default false;
alter table growth_internal.admin_notification_saved add constraint notification_shared_templates_only check (not shared or kind='template');
create table growth_internal.admin_notification_engagement (
 campaign_id uuid not null references growth_internal.admin_notification_campaigns(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 event text not null check(event in ('read','click')),
 created_at timestamptz not null default now(),
 primary key (campaign_id,user_id,event)
);
alter table growth_internal.admin_notification_engagement enable row level security;
revoke all on growth_internal.admin_notification_engagement from public,anon,authenticated;

create function growth_internal.record_admin_notification_read() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if old.read_at is null and new.read_at is not null and new.admin_campaign_id is not null then
  insert into growth_internal.admin_notification_engagement(campaign_id,user_id,event)
  values(new.admin_campaign_id,new.user_id,'read') on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function growth_internal.record_admin_notification_read() from public,anon,authenticated;
create trigger admin_notification_read after update of read_at on public.notifications for each row execute function growth_internal.record_admin_notification_read();

create function public.record_admin_notification_click(p_notification uuid) returns void
language plpgsql security definer set search_path='' as $$
declare cid uuid;
begin
 perform growth_internal.require_active();
 select admin_campaign_id into cid from public.notifications where id=p_notification and user_id=auth.uid() and kind='admin_message' and admin_action is not null;
 if cid is not null then
  insert into growth_internal.admin_notification_engagement(campaign_id,user_id,event) values(cid,auth.uid(),'click') on conflict do nothing;
 end if;
end $$;
revoke all on function public.record_admin_notification_click(uuid) from public,anon;
grant execute on function public.record_admin_notification_click(uuid) to authenticated;

-- Keep old worker RPCs intact and expose only the notification ID needed for clicks.
create function public.claim_push_jobs_v5(p_limit integer default 50)
returns table(job_id uuid,lease_id uuid,token text,kind text,title text,body text,amount integer,source text,action text,notification_id uuid)
language sql security definer set search_path='' as $$
 select c.job_id,c.lease_id,c.token,c.kind,c.title,c.body,c.amount,c.source,c.action,j.notification_id
 from public.claim_push_jobs_v4(p_limit) c join growth_internal.push_jobs j on j.id=c.job_id;
$$;
revoke all on function public.claim_push_jobs_v5(integer) from public,anon,authenticated;
grant execute on function public.claim_push_jobs_v5(integer) to service_role;

-- Existing drafts remain private. Only an owner can alter or delete a template.
create or replace function public.admin_save_notification_item(p_id uuid,p_kind text,p_name text,p_payload jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid; share_item boolean;
begin
 perform growth_internal.require_admin_editor();
 if p_kind is null or p_kind not in ('draft','template') or length(btrim(coalesce(p_name,''))) not between 1 and 80 or jsonb_typeof(p_payload) is distinct from 'object' or octet_length(p_payload::text)>30000 then raise exception 'Invalid saved item.'; end if;
 share_item := p_kind='template' and coalesce(p_payload->>'shared','false')='true';
 if p_id is null then
  insert into growth_internal.admin_notification_saved(actor_id,kind,name,payload,shared) values(auth.uid(),p_kind,btrim(p_name),p_payload,share_item) returning id into result;
 else
  update growth_internal.admin_notification_saved set name=btrim(p_name),payload=p_payload,shared=share_item,updated_at=now() where id=p_id and actor_id=auth.uid() and kind=p_kind returning id into result;
  if result is null then raise exception 'Saved item unavailable.'; end if;
 end if;
 return result;
end $$;
create or replace function public.admin_notification_saved_items(p_kind text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform growth_internal.require_admin_editor();
 if p_kind is null or p_kind not in ('draft','template') then raise exception 'Invalid kind.'; end if;
 return coalesce((select jsonb_agg(row_to_json(q) order by q.updated_at desc) from (select id,name,payload,updated_at,shared,actor_id=auth.uid() as can_modify from growth_internal.admin_notification_saved where kind=p_kind and (actor_id=auth.uid() or (kind='template' and shared)) order by updated_at desc limit 100) q),'[]'::jsonb);
end $$;

-- Keep existing history semantics and attach aggregate counts for each campaign.
alter function public.admin_notification_campaign_history() rename to admin_notification_campaign_history_v1;
revoke all on function public.admin_notification_campaign_history_v1() from public,anon,authenticated;
create function public.admin_notification_campaign_history() returns jsonb language plpgsql security definer set search_path='' as $$
declare items jsonb;
begin
 perform growth_internal.require_admin();
 items := public.admin_notification_campaign_history_v1();
 return coalesce((select jsonb_agg(item || jsonb_build_object(
  'read_count',case when exists(select 1 from growth_internal.admin_notification_campaigns c where c.id::text=item->>'id') then (select count(*) from growth_internal.admin_notification_engagement e where e.campaign_id::text=item->>'id' and e.event='read') else null end,
  'click_count',case when exists(select 1 from growth_internal.admin_notification_campaigns c where c.id::text=item->>'id') then (select count(*) from growth_internal.admin_notification_engagement e where e.campaign_id::text=item->>'id' and e.event='click') else null end) order by ord)
 from jsonb_array_elements(items) with ordinality as rows(item,ord)),'[]'::jsonb);
end $$;
revoke all on function public.admin_notification_campaign_history() from public,anon;
grant execute on function public.admin_notification_campaign_history() to authenticated;
commit;
