-- Run as the database owner only after enabling pg_cron and applying the migration.
do $$
begin
 if not exists(select 1 from pg_extension where extname='pg_cron') then raise exception 'Enable pg_cron first'; end if;
 if exists(select 1 from cron.job where jobname='freelan-user-feature-schedules') then perform cron.unschedule('freelan-user-feature-schedules'); end if;
 perform cron.schedule('freelan-user-feature-schedules','* * * * *','select growth_internal.dispatch_due_user_features()');
end $$;
