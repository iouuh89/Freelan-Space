begin;

-- New read APIs leave the existing search, history and mutation contracts intact.
create index admin_wallet_large_ledger_entries on public.coin_ledger ("createdAt" desc,id desc)
  where abs(amount::bigint)>=1000;
create function public.admin_wallets_filtered(
  p_query text default '', p_status text default 'all', p_min_balance integer default null,
  p_max_balance integer default null, p_held_only boolean default false,
  p_offset integer default 0, p_limit integer default 50, p_target_user uuid default null
) returns table(user_id uuid, public_id text, display_name text, wallet_number text,
  balance integer, held_balance integer, available_balance integer, is_active boolean)
language plpgsql security definer set search_path='' as $$
begin
  perform growth_internal.require_admin();
  if length(coalesce(p_query,'')) > 100 or p_status is null or p_status not in ('all','active','inactive')
     or p_held_only is null or p_offset is null or p_offset < 0 or p_limit is null or p_limit not between 1 and 100
     or p_min_balance < 0 or p_max_balance < 0
     or (p_min_balance is not null and p_max_balance is not null and p_min_balance > p_max_balance) then
    raise exception 'Invalid wallet filters.';
  end if;
  return query select w.id, i.public_id,
    coalesce(nullif(btrim(u.raw_user_meta_data->>'full_name'),''),'Member'),
    w.wallet_number,w.balance,w.held_balance,w.balance-w.held_balance,w.is_active
  from public.wallets w join auth.users u on u.id=w.id
  left join growth_internal.user_identifiers i on i.user_id=w.id
  where (p_target_user is not null and w.id=p_target_user or
         p_target_user is null and i.user_id is not null and
           strpos(lower(w.wallet_number||' '||i.public_id||' '||coalesce(u.raw_user_meta_data->>'full_name','')),lower(btrim(coalesce(p_query,''))))>0)
    and (p_status='all' or w.is_active=(p_status='active'))
    and (p_min_balance is null or w.balance>=p_min_balance)
    and (p_max_balance is null or w.balance<=p_max_balance)
    and (not p_held_only or w.held_balance>0)
  order by w."createdAt" desc,w.id limit p_limit offset p_offset;
end $$;

create function public.admin_wallet_history_filtered(
  p_user uuid, p_offset integer default 0, p_action text default '',
  p_actor text default '', p_reference text default '', p_from date default null, p_to date default null
) returns table(id uuid,action text,amount integer,reason text,actor text,created_at timestamptz,result jsonb)
language plpgsql security definer set search_path='' as $$
begin
  perform growth_internal.require_admin();
  if p_user is null or p_offset is null or p_offset<0 or length(coalesce(p_actor,''))>100
    or length(coalesce(p_reference,''))>100 or length(coalesce(p_action,''))>30
    or (p_from is not null and p_to is not null and p_from>p_to) then
    raise exception 'Invalid history filters.';
  end if;
  return query select o.id,case when o.recipient_id=p_user then 'transfer_received' else o.action end,
    o.amount,o.reason,coalesce(u.email::text,'Deleted administrator'),o.created_at,o.result
  from growth_internal.wallet_operations o left join auth.users u on u.id=o.actor_id
  where p_user in (o.user_id,o.recipient_id)
    and (coalesce(p_action,'')='' or (case when o.recipient_id=p_user then 'transfer_received' else o.action end)=p_action)
    and strpos(lower(coalesce(u.email::text,'Deleted administrator')),lower(btrim(coalesce(p_actor,''))))>0
    and strpos(lower(coalesce(o.result->>'reference',o.id::text)),lower(btrim(coalesce(p_reference,''))))>0
    and (p_from is null or o.created_at >= (p_from::timestamp at time zone 'UTC'))
    and (p_to is null or o.created_at < ((p_to + 1)::timestamp at time zone 'UTC'))
  order by o.created_at desc,o.id desc limit 50 offset p_offset;
end $$;

create function public.admin_wallet_insights() returns jsonb
language plpgsql security definer set search_path='' as $$
begin
  perform growth_internal.require_admin();
  return jsonb_build_object(
    'wallet_count',(select count(*) from public.wallets),
    'total',(select coalesce(sum(w.balance::bigint),0) from public.wallets w),
    'available',(select coalesce(sum((w.balance-w.held_balance)::bigint),0) from public.wallets w),
    'held',(select coalesce(sum(w.held_balance::bigint),0) from public.wallets w),
    'large_entries',coalesce((select jsonb_agg(to_jsonb(x)) from (
      select w.wallet_number, coalesce(nullif(btrim(u.raw_user_meta_data->>'full_name'),''),'Member') as display_name,
        l.amount,l.reason,l."createdAt" as created_at,l.reference_id as reference
      from public.coin_ledger l join public.wallets w on w.id=l.user_id join auth.users u on u.id=w.id
      where l."createdAt">=now()-interval '24 hours' and abs(l.amount::bigint)>=1000
      order by l."createdAt" desc,l.id desc limit 10
    ) x),'[]'::jsonb),
    'long_holds',coalesce((select jsonb_agg(to_jsonb(x)) from (
      select w.wallet_number,coalesce(nullif(btrim(u.raw_user_meta_data->>'full_name'),''),'Member') as display_name,
        w.held_balance, h.created_at as held_since
      from public.wallets w join auth.users u on u.id=w.id
      join lateral (select o.created_at from growth_internal.wallet_operations o
        where o.user_id=w.id and o.action='hold' and (o.result->>'held_before')::integer=0
        order by o.created_at desc,o.id desc limit 1) h on true
      where w.held_balance>0 and h.created_at<now()-interval '7 days'
      order by h.created_at,w.id limit 10
    ) x),'[]'::jsonb)
  );
end $$;

revoke all on function public.admin_wallets_filtered(text,text,integer,integer,boolean,integer,integer,uuid),
  public.admin_wallet_history_filtered(uuid,integer,text,text,text,date,date), public.admin_wallet_insights() from public,anon;
grant execute on function public.admin_wallets_filtered(text,text,integer,integer,boolean,integer,integer,uuid),
  public.admin_wallet_history_filtered(uuid,integer,text,text,text,date,date), public.admin_wallet_insights() to authenticated;
commit;
