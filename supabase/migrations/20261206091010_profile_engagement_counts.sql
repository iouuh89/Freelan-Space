-- Count only this member's approved task submissions, without a page limit.
begin;
create function public.profile_engagement_counts() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform growth_internal.require_active();
  return (
    select jsonb_build_object(
      'follow', count(*) filter (where c.type = 'follow'),
      'comment', count(*) filter (where c.type = 'comment'),
      'like', count(*) filter (where c.type = 'like'),
      'share', count(*) filter (where c.type = 'share')
    )
    from public.submission_history h
    join public.campaigns c on c.id = h.campaign_id
    where h.user_id = auth.uid() and h.status = 'approved'
  );
end $$;
revoke all on function public.profile_engagement_counts() from public, anon;
grant execute on function public.profile_engagement_counts() to authenticated;
commit;
