"""Disposable database coverage for notification enhancements."""
import json
import subprocess
import sys
import unittest
from admin_test_support import enroll_test_admins, test_claims

DB = sys.argv[1]
sys.argv = sys.argv[:1]
E = 'a0000000-0000-4000-8000-000000000001'
E2 = 'a0000000-0000-4000-8000-000000000002'
A = 'a0000000-0000-4000-8000-000000000003'
B = 'a0000000-0000-4000-8000-000000000004'
V = 'a0000000-0000-4000-8000-000000000005'
R = 'a1000000-0000-4000-8000-000000000001'

def sql(q, user=None, role=None, fails=False):
    prefix = (f"set role authenticated; select set_config('request.jwt.claim.sub','{user}',false); select set_config('request.jwt.claims','{{\"aal\":\"aal2\"}}',false); " if user else (f'set role {role}; ' if role else ''))
    p = subprocess.run(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-d',DB,'-c',test_claims(prefix)+q],capture_output=True,text=True)
    if fails:
        if p.returncode == 0: raise AssertionError('unexpected success')
    elif p.returncode: raise AssertionError(p.stderr)
    return (p.stdout.strip().splitlines() or [''])[-1]

def lit(v): return "'" + json.dumps(v).replace("'", "''") + "'::jsonb"
def payload(**kwargs):
    return {'channel':'in_app','audience':'selected','users':[A,B],'action':'tasks','translations':{'en':{'title':'Hi {{name}}','body':'Hello {{name}}'}},**kwargs}

class AdvancedNotifications(unittest.TestCase):
    def test_audiences_metrics_and_templates(self):
        sql('insert into auth.users(id,raw_user_meta_data) values '+','.join(f"('{u}','{{\"full_name\":\"{name}\"}}')" for u,name in [(E,'Editor'),(E2,'Editor Two'),(A,'Alice'),(B,'Bob'),(V,'Viewer')]))
        sql(f"insert into public.admin_members(user_id,role) values ('{E}','editor'),('{E2}','editor'),('{V}','viewer')")
        enroll_test_admins(DB)
        sql("select public.set_notification_language('ml')", A)
        sql(f"insert into growth_internal.push_tokens(user_id,token) values ('{A}','synthetic-device-token-advanced')")
        options=payload(filters={'language':'ml','push_enabled':True,'exclude':[], 'daily_limit':1})
        self.assertEqual(json.loads(sql(f"select public.admin_notification_audience_stats_v2({lit(options)})",E))['users'],1)
        sql(f"select public.admin_notification_audience_stats_v2({lit(options)})",V,fails=True)
        sql(f"select public.admin_submit_notification_campaign_v1('{R}',{lit(options)},null)",E,fails=True)
        result=json.loads(sql(f"select public.admin_submit_notification_campaign('{R}',{lit(options)},null)",E))
        self.assertEqual(result['recipients'],1)
        self.assertEqual(sql(f"select title from public.notifications where user_id='{A}' and admin_campaign_id='{result['id']}'"),'Hi Alice')
        self.assertEqual(json.loads(sql(f"select public.admin_notification_audience_stats_v2({lit(options)})",E))['users'],0)
        self.assertEqual(json.loads(sql(f"select public.admin_submit_notification_campaign('{R}',{lit(options)},null)",E))['id'],result['id'])
        nid=sql(f"select id from public.notifications where user_id='{A}' and admin_campaign_id='{result['id']}'")
        sql(f"select public.record_admin_notification_click('{nid}')",B)
        sql(f"select public.record_admin_notification_click('{nid}')",A)
        sql(f"select public.record_admin_notification_click('{nid}')",A)
        sql(f"update public.notifications set read_at=now() where id='{nid}'",A)
        history=json.loads(sql('select public.admin_notification_campaign_history()',E))
        self.assertEqual((history[0]['read_count'],history[0]['click_count']),(1,1))
        sql(f"delete from public.notifications where id='{nid}'")
        history=json.loads(sql('select public.admin_notification_campaign_history()',E))
        self.assertEqual((history[0]['read_count'],history[0]['click_count']),(1,1))
        shared=sql(f"select public.admin_save_notification_item(null,'template','Shared',{lit({'shared':True,'campaign':payload()})})",E)
        sql(f"select public.admin_save_notification_item(null,'draft','Private',{lit({'campaign':payload()})})",E)
        self.assertEqual(len(json.loads(sql("select public.admin_notification_saved_items('template')",E2))),1)
        self.assertEqual(json.loads(sql("select public.admin_notification_saved_items('draft')",E2)),[])
        sql(f"select public.admin_save_notification_item('{shared}','template','Hijack','{{}}')",E2,fails=True)
        bad=payload(filters={'exclude':['not-a-uuid']})
        sql(f"select public.admin_submit_notification_campaign('a1000000-0000-4000-8000-000000000002',{lit(bad)},null)",E,fails=True)
        noimage=payload(image_path='00000000-0000-4000-8000-000000000000.png')
        sql(f"select public.admin_submit_notification_campaign('a1000000-0000-4000-8000-000000000003',{lit(noimage)},null)",E,fails=True)
        # A due recurring fixture creates one future occurrence transactionally.
        recurring=payload(recurrence='daily',repeat_until='2099-01-01T00:00:00Z')
        cid=sql(f"insert into growth_internal.admin_notification_campaigns(actor_id,request_id,payload,scheduled_at) values('{E}',gen_random_uuid(),{lit(recurring)},now()-interval '1 minute') returning id")
        self.assertEqual(sql('select growth_internal.dispatch_due_admin_notifications()'),'1')
        self.assertEqual(sql(f"select count(*) from growth_internal.admin_notification_campaigns where actor_id='{E}' and payload->>'recurrence'='daily' and status='scheduled'"),'1')
        self.assertEqual(sql(f"select status from growth_internal.admin_notification_campaigns where id='{cid}'"),'sent')

if __name__=='__main__': unittest.main()
