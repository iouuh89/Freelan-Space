-- Admin support reference lookup is limited to references in the ticket owner's messages.
begin;
create function public.admin_support_reference_details(p_ticket uuid, p_reference text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare ticket_owner uuid; matches jsonb;
begin
 perform growth_internal.require_admin();
 if p_ticket is null or p_reference is null or p_reference !~ '^([0-9]{12}|(RG|RF)[0-9]{10})$' then
  raise exception 'Invalid reference';
 end if;
 select t.user_id into ticket_owner from growth_internal.support_tickets t where t.id=p_ticket;
 if not found then raise exception 'Support chat unavailable'; end if;
 if ticket_owner is null or not exists (
  select 1 from growth_internal.support_messages m
  cross join lateral pg_catalog.regexp_split_to_table(m.body, E'\r?\n') as line(value)
  where m.ticket_id=p_ticket and not m.is_admin and m.author_id=ticket_owner
    and pg_catalog.btrim(line.value, E' \t') ~ ('^Reference:[[:blank:]]*' || p_reference || '[[:blank:]]*$')
 ) then return '[]'::jsonb; end if;

 select coalesce(jsonb_agg(item order by kind), '[]'::jsonb) into matches from (
  select 'campaign' as kind, jsonb_build_object(
   'kind','campaign', 'reference', c.order_id,
   'details',jsonb_strip_nulls(jsonb_build_object(
    'campaign_id', c.id, 'owner_id', c."ownerId", 'owner_email', u.email,
    'type', c.type, 'status', c.status, 'paused', c.paused,
    'link', c.link, 'instagram_username', c.instagram_username,
    'requested', c.requested, 'remaining', c.remaining,
    'reward_per_task', c.reward_per_task, 'task_instructions', c.task_instructions,
    'created_at', c."createdAt",
    'pending_submissions',(select count(*) from public.campaign_claims cl where cl.campaign_id=c.id and cl.status='pending'),
    'approved_submissions',(select count(*) from public.campaign_claims cl where cl.campaign_id=c.id and cl.status='approved'),
    'rejected_submissions',(select count(*) from public.campaign_claims cl where cl.campaign_id=c.id and cl.status='rejected')
   ))) as item
  from public.campaigns c left join auth.users u on u.id=c."ownerId"
  where c.order_id=p_reference and c."ownerId"=ticket_owner
  union all
  select 'transaction' as kind, jsonb_build_object(
   'kind','transaction', 'reference', l.reference_id,
   'details',jsonb_strip_nulls(jsonb_build_object(
    'transaction_id',l.id, 'user_id',l.user_id, 'user_email',u.email,
    'amount',l.amount, 'reason',l.reason, 'created_at',l."createdAt",
    'campaign_id',l.campaign_id, 'transfer_id',l.transfer_id,
    'transfer_sender_id',t.sender_id, 'transfer_recipient_id',t.recipient_id,
    'transfer_recipient_wallet',t.recipient_wallet, 'transfer_amount',t.amount,
    'purchase_id',o.id, 'purchase_plan',o.plan_id, 'purchase_coins',o.coins,
    'purchase_amount_paise',o.amount_paise, 'purchase_currency',o.currency,
    'purchase_status',o.status, 'purchase_created_at',o.created_at, 'purchase_credited_at',o.credited_at
   ))) as item
  from public.coin_ledger l left join auth.users u on u.id=l.user_id
  left join public.wallet_transfers t on t.id=l.transfer_id
  left join public.coin_purchase_orders o on o.id=l.purchase_order_id and o.user_id=ticket_owner
  where l.reference_id=p_reference and l.user_id=ticket_owner
  union all
  select 'payment' as kind, jsonb_build_object(
   'kind','payment', 'reference',r.reference_id,
   'details',jsonb_strip_nulls(jsonb_build_object(
    'sender_id',r.sender_id, 'recipient_wallet',r.recipient_wallet,
    'recipient_name',r.recipient_name, 'payment_amount',r.amount,
    'payment_status',r.status, 'failure_code',r.failure_code, 'created_at',r.created_at
   ))) as item
  from growth_internal.wallet_payment_results r
  where r.reference_id=p_reference and r.sender_id=ticket_owner and r.status='failure'
 ) result;
 return matches;
end $$;
revoke all on function public.admin_support_reference_details(uuid,text) from public,anon;
grant execute on function public.admin_support_reference_details(uuid,text) to authenticated;
commit;
