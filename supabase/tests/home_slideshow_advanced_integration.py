"""Advanced slideshow contracts; isolated disposable local PostgreSQL only."""
from admin_test_support import enroll_test_admins
import base64
import subprocess
import sys
import unittest

DB = sys.argv[1]
sys.argv = sys.argv[:1]
EDITOR = '72000000-0000-4000-8000-000000000001'
VIEWER = '72000000-0000-4000-8000-000000000002'
USER = '72000000-0000-4000-8000-000000000003'
CAMPAIGN = '72000000-0000-4000-8000-000000000004'
PNG = base64.b64encode(bytes.fromhex('89504e470d0a1a0a') + b'a' * 40).decode()

def sql(query, user=None, role='authenticated', fails=False):
    prefix = f'set role {role}; ' if role else ''
    if user:
        prefix += f"select set_config('request.jwt.claim.sub','{user}',false); select set_config('request.jwt.claims','{{\"aal\":\"aal2\"}}',false); "
    result = subprocess.run(['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-d', DB, '-c', prefix + query], capture_output=True, text=True)
    if fails and result.returncode == 0: raise AssertionError('Unexpected success: ' + query)
    if not fails and result.returncode: raise AssertionError(result.stderr)
    return (result.stdout.strip().splitlines() or [''])[-1]

class Advanced(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sql(f"insert into auth.users(id) values ('{EDITOR}'),('{VIEWER}'),('{USER}'); insert into public.admin_members(user_id,role) values ('{EDITOR}','editor'),('{VIEWER}','viewer')", role=None)
        sql(f"insert into public.campaigns(id,\"ownerId\",type,link,status,requested,remaining,\"createdAt\") values ('{CAMPAIGN}','{USER}','like','https://instagram.com/p/TEST/','active',4,4,now()-interval '2 minutes')", role=None)
        enroll_test_admins(DB)

    def test_images_report_duplicate_and_recycle(self):
        slide = sql(f"select public.admin_add_home_slide('Test','image/png','{PNG}')", EDITOR)
        update = f"select public.admin_update_home_slide_advanced('{slide}','Test',null,null,false,true,null,null,'tasks','image/png','{PNG}',false,'{CAMPAIGN}')"
        sql(update, VIEWER, fails=True)
        sql(update, EDITOR)
        self.assertEqual(sql(f"select image_ml_base64 from public.home_slide_advanced() where id='{slide}'", USER), PNG)
        self.assertEqual(sql(f"select campaign_id from public.home_slide_advanced() where id='{slide}'", USER), CAMPAIGN)
        sql(f"update public.campaigns set \"createdAt\"=now() where id='{CAMPAIGN}'", role=None)
        self.assertEqual(sql(f"select campaign_id is null from public.home_slide_advanced() where id='{slide}'", VIEWER), 't')
        self.assertEqual(sql(f"select campaign_id from public.home_slide_advanced() where id='{slide}'", USER), CAMPAIGN)
        sql(f"update public.campaigns set \"createdAt\"=now()-interval '2 minutes' where id='{CAMPAIGN}'", role=None)
        sql(f"select public.admin_update_home_slide_advanced('{slide}','Bad',null,null,false,true,null,null,'wallet',null,null,false,'{CAMPAIGN}')", EDITOR, fails=True)
        sql(f"select public.admin_update_home_slide('{slide}','Test',null,null,false,true,null,null,'wallet')", EDITOR)
        self.assertEqual(sql(f"select campaign_id is null from public.home_slide_advanced() where id='{slide}'", USER), 't')
        sql(update, EDITOR)
        sql(f"select public.record_home_slide_activity('{slide}','click')", USER)
        self.assertEqual(sql(f"select viewers||':'||clickers from public.admin_home_slide_report(7) where id='{slide}'", VIEWER), '1:1')
        sql('select * from public.admin_home_slide_report(365)', VIEWER, fails=True)
        copy = sql(f"select public.admin_duplicate_home_slide('{slide}')", EDITOR)
        self.assertEqual(sql(f"select is_draft from public.admin_home_slide_details() where id='{copy}'", VIEWER), 't')
        self.assertEqual(sql(f"select image_ml_base64 from public.admin_home_slide_advanced() where id='{copy}'", VIEWER), PNG)
        sql(f"select public.admin_delete_home_slide('{slide}')", EDITOR)
        self.assertEqual(sql(f"select count(*) from public.home_slides() where id='{slide}'", USER), '0')
        self.assertEqual(sql(f"select count(*) from public.admin_recycled_home_slides() where id='{slide}'", VIEWER), '1')
        sql(f"select public.admin_restore_home_slide('{slide}')", VIEWER, fails=True)
        sql(f"select public.admin_restore_home_slide('{slide}')", EDITOR)
        self.assertEqual(sql(f"select is_draft||':'||viewers||':'||clickers from public.admin_home_slide_details() where id='{slide}'", VIEWER), 'true:1:1')
        self.assertEqual(sql(f"select count(*) from public.home_slides() where id='{slide}'", USER), '0')
        sql(f"select public.admin_delete_home_slide('{slide}'); select public.admin_purge_home_slide('{slide}')", EDITOR)
        self.assertEqual(sql(f"select count(*) from public.admin_recycled_home_slides() where id='{slide}'", VIEWER), '0')
        sql('select * from growth_internal.home_slide_recycle', USER, fails=True)
        sql('select * from public.home_slide_advanced()', role='anon', fails=True)
        sql(f"select public.admin_delete_home_slide('{copy}')", EDITOR)
        for index in range(8):
            sql(f"select public.admin_add_home_slide('Slot {index}','image/png','{PNG}')", EDITOR)
        sql(f"select public.admin_restore_home_slide('{copy}')", EDITOR, fails=True)
        self.assertEqual(sql(f"select count(*) from public.admin_recycled_home_slides() where id='{copy}'", VIEWER), '1')

if __name__ == '__main__': unittest.main()
