"""Advanced notification coverage; use only with the disposable integration runner."""
import json
import subprocess
import sys
import unittest
from admin_test_support import enroll_test_admins, test_claims

DB = sys.argv[1]
sys.argv = sys.argv[:1]
EDITOR = '94000000-0000-4000-8000-000000000011'
VIEWER = '94000000-0000-4000-8000-000000000012'
A = '94000000-0000-4000-8000-000000000013'
B = '94000000-0000-4000-8000-000000000014'
BLOCKED = '94000000-0000-4000-8000-000000000015'
REQUEST = '95000000-0000-4000-8000-000000000001'


def sql(query, user=None, role=None, aal='aal2', fails=False):
    prefix = (f"set role authenticated; select set_config('request.jwt.claim.sub','{user}',false); "
              f"select set_config('request.jwt.claims','{{\"email\":\"synthetic@example.test\",\"aal\":\"{aal}\"}}',false); " if user else (f'set role {role}; ' if role else ''))
    p = subprocess.run(['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-d', DB, '-c', test_claims(prefix) + query], capture_output=True, text=True)
    if fails:
        if p.returncode == 0: raise AssertionError('Unexpected success: ' + query)
    elif p.returncode:
        raise AssertionError(p.stderr)
    return (p.stdout.strip().splitlines() or [''])[-1]


def literal(value):
    return "'" + json.dumps(value, ensure_ascii=False).replace("'", "''") + "'::jsonb"


def payload(**kwargs):
    return {'channel': 'push', 'audience': 'selected', 'users': [A, B], 'action': 'tasks',
            'translations': {'en': {'title': 'Hello', 'body': 'World'}, 'ml': {'title': 'Namaskaram', 'body': 'Message'}}, **kwargs}


def submit(request, data, schedule='null'):
    return f"select public.admin_submit_notification_campaign('{request}',{literal(data)},{schedule})"


class Campaigns(unittest.TestCase):
    def test_campaigns(self):
        sql('insert into auth.users(id) values ' + ','.join(f"('{u}')" for u in (EDITOR, VIEWER, A, B, BLOCKED)))
        sql(f"update auth.users set created_at=now()-interval '60 days', last_sign_in_at=now()-interval '60 days' where id in ('{A}','{B}')")
        sql(f"update auth.users set created_at=now()-interval '2 days',last_sign_in_at=now()-interval '1 day' where id='{A}'")
        sql(f"insert into public.admin_members(user_id,role) values ('{EDITOR}','editor'),('{VIEWER}','viewer')")
        enroll_test_admins(DB)
        sql(f"insert into public.user_access(user_id,blocked) values ('{BLOCKED}',true)")
        sql(f"insert into growth_internal.push_tokens(user_id,token) values ('{A}','synthetic-token-campaign-a'),('{B}','synthetic-token-campaign-b')")
        sql("select public.set_notification_language('ml')", A)
        sql("select public.set_notification_language('xx')", A, fails=True)
        sql(submit(REQUEST, payload()), VIEWER, fails=True)
        sql(submit(REQUEST, payload()), EDITOR, aal='aal1', fails=True)
        sql(submit(REQUEST, payload()), role='anon', fails=True)
        self.assertEqual(json.loads(sql("select public.admin_notification_audience_stats('new','[]')", EDITOR))['users'], 3)
        self.assertEqual(json.loads(sql("select public.admin_notification_audience_stats('active','[]')", EDITOR))['users'], 1)
        result = json.loads(sql(submit(REQUEST, payload()), EDITOR))
        self.assertEqual(result['recipients'], 2)
        self.assertEqual(json.loads(sql(submit(REQUEST, payload()), EDITOR))['id'], result['id'])
        sql(submit(REQUEST, payload(action='wallet')), EDITOR, fails=True)
        self.assertEqual(sql(f"select title||':'||admin_action from public.notifications where user_id='{A}' and kind='admin_message'"), 'Namaskaram:tasks')
        self.assertEqual(sql(f"select title from public.notifications where user_id='{B}' and kind='admin_message'"), 'Hello')
        self.assertEqual(sql(f"select count(*) from public.notifications where user_id='{A}' and kind='admin_message'", A), '0')
        self.assertEqual(sql('select count(*) from growth_internal.admin_push_outcomes'), '2')
        sql("update growth_internal.push_jobs set status='sent' where token_id=(select id from growth_internal.push_tokens where user_id='" + A + "')")
        sql(f"delete from public.notifications where user_id='{A}' and kind='admin_message'")
        history = json.loads(sql('select public.admin_notification_campaign_history()', VIEWER))
        self.assertEqual(history[0]['sent'], 1)
        self.assertEqual(history[0]['queued'], 1)
        self.assertEqual(len(history[0]['recipient_details']), 2)
        self.assertTrue(all(item['email'] == 'synthetic@example.test' for item in history[0]['recipient_details']))
        sql('select * from public.claim_push_jobs_v4(1)', A, fails=True)
        self.assertEqual(sql("select action from public.claim_push_jobs_v4(1)", role='service_role'), 'tasks')
        sql(submit('95000000-0000-4000-8000-000000000002', payload(users=[BLOCKED])), EDITOR, fails=True)
        sql(submit('95000000-0000-4000-8000-000000000003', payload(action='https://example.test')), EDITOR, fails=True)
        sql(submit('95000000-0000-4000-8000-000000000006', payload(users=[EDITOR])), EDITOR, fails=True)
        sql(submit('95000000-0000-4000-8000-000000000007', payload(translations={'en': {'title': 'Hello', 'body': '[placeholder]'}})), EDITOR, fails=True)
        sql(submit('95000000-0000-4000-8000-000000000004', payload(), "now()+interval '1 hour'"), EDITOR, fails=True)  # no cron in test fixture
        draft = sql(f"select public.admin_save_notification_item(null,'draft','Draft',{literal({'campaign': payload()})})", EDITOR)
        self.assertEqual(len(json.loads(sql("select public.admin_notification_saved_items('draft')", EDITOR))), 1)
        sql(f"select public.admin_save_notification_item('{draft}','draft','Changed','{{}}')", VIEWER, fails=True)
        sql(f"select public.admin_delete_notification_item('{draft}')", VIEWER, fails=True)
        sql(f"select public.admin_delete_notification_item('{draft}')", EDITOR)
        self.assertEqual(json.loads(sql("select public.admin_notification_saved_items('draft')", EDITOR)), [])
        # Exercise the cron callback directly with a due fixture, and cancellation.
        campaign = sql(f"insert into growth_internal.admin_notification_campaigns(actor_id,request_id,payload,scheduled_at) values ('{EDITOR}',gen_random_uuid(),{literal(payload(channel='in_app', audience='new'))},now()-interval '1 minute') returning id")
        sql('select growth_internal.dispatch_due_admin_notifications()', EDITOR, fails=True)
        self.assertEqual(sql('select growth_internal.dispatch_due_admin_notifications()'), '1')
        self.assertEqual(sql(f"select recipient_count from growth_internal.admin_notification_campaigns where id='{campaign}'"), '3')
        self.assertEqual(sql('select growth_internal.dispatch_due_admin_notifications()'), '0')
        no_device = sql(f"insert into growth_internal.admin_notification_campaigns(actor_id,request_id,payload,scheduled_at) values ('{EDITOR}',gen_random_uuid(),{literal(payload(users=[EDITOR]))},now()-interval '1 minute') returning id")
        self.assertEqual(sql('select growth_internal.dispatch_due_admin_notifications()'), '1')
        self.assertEqual(sql(f"select status from growth_internal.admin_notification_campaigns where id='{no_device}'"), 'failed')
        later = sql(f"insert into growth_internal.admin_notification_campaigns(actor_id,request_id,payload,scheduled_at) values ('{EDITOR}',gen_random_uuid(),{literal(payload())},now()+interval '1 hour') returning id")
        sql(f"select public.admin_cancel_notification_campaign('{later}')", VIEWER, fails=True)
        sql(f"select public.admin_cancel_notification_campaign('{later}')", EDITOR)
        self.assertEqual(sql(f"select status from growth_internal.admin_notification_campaigns where id='{later}'"), 'cancelled')

if __name__ == '__main__': unittest.main()
