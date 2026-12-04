"""Feature studio behavior and permissions; disposable local PostgreSQL only."""
from admin_test_support import enroll_test_admins, test_claims
import json
import subprocess
import sys
import unittest

DB=sys.argv[1]; sys.argv=sys.argv[:1]
E='73000000-0000-4000-8000-000000000001'
V='73000000-0000-4000-8000-000000000002'
NEW='73000000-0000-4000-8000-000000000003'
OLD='73000000-0000-4000-8000-000000000004'

def sql(query, uid=None, role='authenticated', fails=False):
    prefix=f'set role {role}; ' if role else ''
    if uid: prefix += f"select set_config('request.jwt.claim.sub','{uid}',false); "
    result=subprocess.run(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-d',DB,'-c',test_claims(prefix)+query],capture_output=True,text=True)
    if fails and result.returncode == 0: raise AssertionError('Unexpected success: '+query)
    if not fails and result.returncode: raise AssertionError(result.stderr)
    return (result.stdout.strip().splitlines() or [''])[-1]

class Studio(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sql(f"insert into auth.users(id,created_at) values ('{E}',now()),('{V}',now()),('{NEW}',now()),('{OLD}',now()-interval '40 days'); insert into public.admin_members(user_id,role) values ('{E}','editor'),('{V}','viewer');",role=None)
        enroll_test_admins(DB)

    def test_permissions_bulk_history_snapshots_audience_and_usage(self):
        sql("select public.admin_bulk_user_features(array['task_search'],false)",V,fails=True)
        sql("select public.admin_bulk_user_features(array['task_search','unknown'],false)",E,fails=True)
        self.assertTrue(json.loads(sql('select public.user_feature_settings()',NEW))['task_search'])
        sql("select public.admin_bulk_user_features(array['task_search','coin_goal'],false)",E)
        self.assertFalse(json.loads(sql('select public.user_feature_settings()',NEW))['task_search'])
        self.assertEqual(sql("select count(*) from public.admin_user_feature_history('task_search') where source='bulk' and old_enabled and not new_enabled",V),'1')
        snapshot=sql("select public.admin_save_user_feature_snapshot('Before enabling')",E)
        sql("select public.admin_set_user_feature('task_search',true)",E)
        sql(f"select public.admin_restore_user_feature_snapshot('{snapshot}')",V,fails=True)
        sql(f"select public.admin_restore_user_feature_snapshot('{snapshot}')",E)
        self.assertFalse(json.loads(sql('select public.user_feature_settings()',NEW))['task_search'])
        sql("select public.admin_set_user_feature('task_search',true)",E)
        sql("select public.admin_set_user_feature_audience('task_search','new_30_days')",E)
        self.assertTrue(json.loads(sql('select public.user_feature_settings()',NEW))['task_search'])
        self.assertFalse(json.loads(sql('select public.user_feature_settings()',OLD))['task_search'])
        self.assertEqual(sql("select count(*) from public.admin_user_feature_history('task_search') where change_kind='audience' and old_audience='all' and new_audience='new_30_days'",V),'1')
        audience_snapshot=sql("select public.admin_save_user_feature_snapshot('Audience')",E)
        sql("select public.admin_set_user_feature_audience('task_search','all')",E)
        self.assertTrue(json.loads(sql('select public.user_feature_settings()',OLD))['task_search'])
        sql(f"select public.admin_restore_user_feature_snapshot('{audience_snapshot}')",E)
        self.assertFalse(json.loads(sql('select public.user_feature_settings()',OLD))['task_search'])
        sql("select public.admin_set_user_feature_audience('daily_bonus','new_30_days')",E,fails=True)
        sql("select public.record_user_feature_usage('coin_summary'); select public.record_user_feature_usage('coin_summary')",NEW)
        self.assertEqual(sql("select users||':'||tracked from public.admin_user_feature_usage() where feature_key='coin_summary'",V),'1:true')
        self.assertEqual(sql("select tracked from public.admin_user_feature_usage() where feature_key='task_search'",V),'f')
        sql("select public.record_user_feature_usage('quiet_hours')",NEW)
        self.assertEqual(sql("select users||':'||tracked from public.admin_user_feature_usage() where feature_key='quiet_hours'",V),'1:true')
        sql("select * from growth_internal.user_feature_usage",NEW,fails=True)
        sql("select public.record_user_feature_usage('coin_summary')",role='anon',fails=True)
        sql(f"select public.admin_delete_user_feature_snapshot('{snapshot}')",E)

    def test_scheduled_dispatch_and_cancellation(self):
        # Cron is absent in local fixtures; seed a due job as owner to test dispatcher.
        sql("select public.admin_schedule_user_feature('task_search',false,now()+interval '1 hour')",E,fails=True)
        job=sql(f"insert into growth_internal.user_feature_schedules(feature_key,enabled,scheduled_at,actor_id) values ('task_search',false,now()-interval '1 minute','{E}') returning id",role=None)
        self.assertEqual(sql('select growth_internal.dispatch_due_user_features()',role=None),'1')
        self.assertEqual(sql(f"select status from growth_internal.user_feature_schedules where id='{job}'",role=None),'applied')
        self.assertEqual(sql(f"select count(*) from public.admin_user_feature_history('task_search') where source='scheduled' and actor_id='{E}'",V),'1')
        job=sql(f"insert into growth_internal.user_feature_schedules(feature_key,enabled,scheduled_at,actor_id) values ('task_search',true,now()+interval '1 hour','{E}') returning id",role=None)
        sql("select public.admin_set_user_feature('task_search',true)",E)
        self.assertEqual(sql(f"select status from growth_internal.user_feature_schedules where id='{job}'",role=None),'cancelled')

if __name__=='__main__': unittest.main(verbosity=2)
