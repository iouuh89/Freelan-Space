"""Home slideshow studio contracts; run only in a disposable local database."""
from admin_test_support import enroll_test_admins
import base64
import subprocess
import sys
import unittest

DB = sys.argv[1]
sys.argv = sys.argv[:1]
EDITOR = '71000000-0000-4000-8000-000000000001'
VIEWER = '71000000-0000-4000-8000-000000000002'
USER = '71000000-0000-4000-8000-000000000003'
BLOCKED = '71000000-0000-4000-8000-000000000004'
PNG = base64.b64encode(bytes.fromhex('89504e470d0a1a0a') + b'a' * 40).decode()

def sql(query, user=None, role='authenticated', fails=False):
    prefix = f'set role {role}; ' if role else ''
    if user:
        prefix += f"select set_config('request.jwt.claim.sub','{user}',false); select set_config('request.jwt.claims','{{\"aal\":\"aal2\"}}',false); "
    result = subprocess.run(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-d',DB,'-c',prefix+query], capture_output=True, text=True)
    if fails and result.returncode == 0: raise AssertionError('Unexpected success: '+query)
    if not fails and result.returncode: raise AssertionError(result.stderr)
    return (result.stdout.strip().splitlines() or [''])[-1]

class Studio(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sql(f"insert into auth.users(id) values ('{EDITOR}'),('{VIEWER}'),('{USER}'),('{BLOCKED}'); "
            f"insert into public.admin_members(user_id,role) values ('{EDITOR}','editor'),('{VIEWER}','viewer'); "
            f"insert into public.user_access(user_id,blocked) values ('{BLOCKED}',true)", role=None)
        enroll_test_admins(DB)

    def test_drafts_schedules_order_actions_and_analytics(self):
        create = f"select public.admin_create_home_slide_draft('Draft','image/png','{PNG}')"
        sql(create, VIEWER, fails=True)
        slide = sql(create, EDITOR)
        self.assertEqual(sql(f"select count(*) from public.home_slides() where id='{slide}'",USER), '0')
        self.assertEqual(sql(f"select is_draft from public.admin_home_slide_details() where id='{slide}'", VIEWER),'t')
        update = f"select public.admin_update_home_slide('{slide}','Updated',null,null,false,true,now()+interval '1 day',now()+interval '2 days','wallet')"
        sql(update, USER, fails=True)
        sql(update, VIEWER, fails=True)
        sql(update, EDITOR)
        self.assertEqual(sql(f"select count(*) from public.home_slides() where id='{slide}'", USER), '0')
        sql(f"select public.record_home_slide_activity('{slide}','view')",USER)
        self.assertEqual(sql(f"select viewers from public.admin_home_slide_details() where id='{slide}'",VIEWER),'0')
        sql(f"select public.admin_update_home_slide('{slide}','Updated',null,null,false,true,now()-interval '1 day',now()+interval '1 day','wallet')", EDITOR)
        self.assertEqual(sql(f"select destination from public.home_slide_destinations() where id='{slide}'",USER), 'wallet')
        sql(f"select public.record_home_slide_activity('{slide}','view')",BLOCKED,fails=True)
        sql(f"select public.record_home_slide_activity('{slide}','view'); select public.record_home_slide_activity('{slide}','view'); select public.record_home_slide_activity('{slide}','click')", USER)
        self.assertEqual(sql(f"select viewers||':'||clickers from public.admin_home_slide_details() where id='{slide}'",VIEWER),'1:1')
        sql(f"select public.record_home_slide_activity('{slide}','view')",role='anon',fails=True)
        sql('select * from growth_internal.home_slide_activity',USER,fails=True)
        sql(f"select public.admin_update_home_slide('{slide}','bad',null,null,false,true,now(),now()-interval '1 day','wallet')",EDITOR,fails=True)
        sql(f"select public.admin_update_home_slide('{slide}','bad',null,null,false,true,null,null,'external')",EDITOR,fails=True)
        sql(f"select public.admin_update_home_slide('{slide}','bad','image/png','YQ==',false,true,null,null,'none')",EDITOR,fails=True)
        one='00000000-0000-4000-8000-000000000001'
        two='00000000-0000-4000-8000-000000000002'
        sql(f"select public.admin_reorder_home_slides(array['{slide}'::uuid,'{one}'::uuid,'{one}'::uuid])",EDITOR,fails=True)
        sql(f"select public.admin_reorder_home_slides(array['{slide}'::uuid,'{one}'::uuid,'{two}'::uuid])",EDITOR)
        self.assertEqual(sql('select id from public.home_slides() order by sort_order limit 1',USER),slide)
        sql(f"select public.admin_update_home_slide('{slide}','Expired',null,null,false,true,now()-interval '2 days',now()-interval '1 day','wallet')", EDITOR)
        self.assertEqual(sql(f"select count(*) from public.home_slides() where id='{slide}'",USER),'0')
        sql(f"select public.admin_set_home_slide_enabled('{slide}',false)",EDITOR)
        self.assertEqual(sql(f"select count(*) from public.home_slides() where id='{slide}'",USER),'0')

if __name__ == '__main__': unittest.main(verbosity=2)
