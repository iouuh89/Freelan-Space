begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('notification-images','notification-images',true,524288,array['image/png','image/jpeg']) on conflict(id) do nothing;
create policy notification_image_upload on storage.objects for insert to authenticated
 with check(bucket_id='notification-images' and name ~ '^[a-f0-9-]{36}\.(png|jpg)$' and public.app_release_editor());
create policy notification_image_editor_read on storage.objects for select to authenticated
 using(bucket_id='notification-images' and public.app_release_editor());
alter table public.notifications add column admin_image_path text check (admin_image_path is null or (kind='admin_message' and admin_image_path ~ '^[a-f0-9-]{36}\.(png|jpg)$'));
alter table public.notifications add column admin_action_target uuid references public.campaigns(id) on delete set null;
create function public.claim_push_jobs_v6(p_limit integer default 50)
returns table(job_id uuid,lease_id uuid,token text,kind text,title text,body text,amount integer,source text,action text,notification_id uuid,image_path text,action_target uuid)
language sql security definer set search_path='' as $$
 select c.job_id,c.lease_id,c.token,c.kind,c.title,c.body,c.amount,c.source,c.action,c.notification_id,n.admin_image_path,n.admin_action_target
 from public.claim_push_jobs_v5(p_limit) c join public.notifications n on n.id=c.notification_id;
$$;
revoke all on function public.claim_push_jobs_v6(integer) from public,anon,authenticated;
grant execute on function public.claim_push_jobs_v6(integer) to service_role;
commit;
