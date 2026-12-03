-- Run once after enabling pg_cron if it was unavailable during the migration.
-- Run as the database owner in the intended project.
select cron.schedule('freelan-admin-notification-campaigns', '* * * * *',
  'select growth_internal.dispatch_due_admin_notifications()');
