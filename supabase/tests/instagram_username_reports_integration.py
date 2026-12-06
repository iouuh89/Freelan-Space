"""Ownership report, private proof and approved claim contract (local fixtures)."""
import json
import subprocess
import sys
import unittest

from admin_test_support import enroll_test_admins, test_claims

DB = sys.argv.pop(1)
EDITOR = '75000000-0000-4000-8000-000000000011'
VIEWER = '75000000-0000-4000-8000-000000000012'
OWNER = '75000000-0000-4000-8000-000000000013'
REPORTER = '75000000-0000-4000-8000-000000000014'


def sql(query, uid=None, role='authenticated', fails=False):
    prefix = f'set role {role}; ' if role else ''
    if uid:
        prefix += f"select set_config('request.jwt.claim.sub','{uid}',false); "
    result = subprocess.run(
        ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-d', DB, '-c',
         test_claims(prefix) + query], capture_output=True, text=True)
    if fails and result.returncode == 0:
        raise AssertionError(f'Unexpected success: {query}')
    if not fails and result.returncode:
        raise AssertionError(result.stderr)
    return (result.stdout.strip().splitlines() or [''])[-1]


REPORT = '75000000-0000-4000-8000-000000000001'
PREFIX = f'{REPORTER}/{REPORT}'
BUCKET = 'instagram-report-proof'


class InstagramUsernameReports(unittest.TestCase):
    def test_review_controls_and_one_time_claim(self):
        sql(f"""insert into auth.users(id) values
            ('{EDITOR}'),('{VIEWER}'),('{OWNER}'),('{REPORTER}');
            insert into public.admin_members(user_id,role) values
            ('{EDITOR}','editor'),('{VIEWER}','viewer');""", role=None)
        enroll_test_admins(DB)
        sql("select public.add_instagram_account('Example')", OWNER)
        sql("select public.add_instagram_account('OtherHandle')", OWNER)

        def add_proof(path, mime, actor):
            sql(f"""insert into storage.objects(bucket_id,name,metadata) values
                ('{BUCKET}','{path}','{{"mimetype":"{mime}","size":112}}')""", actor,
                fails=actor != REPORTER)

        submit = f"select public.submit_instagram_username_report('{REPORT}',' @EXAMPLE ')"
        screenshot = f'{PREFIX}/screenshot.png'
        add_proof(screenshot, 'image/png', OWNER)
        add_proof(screenshot, 'image/png', REPORTER)
        sql(submit, REPORTER, fails=True)
        add_proof(f'{PREFIX}/recording.mp4', 'video/mp4', REPORTER)
        sql(submit, REPORTER)
        sql(submit, REPORTER, fails=True)
        select_proofs = f"select count(*) from storage.objects where bucket_id='{BUCKET}'"
        self.assertEqual(sql(select_proofs, OWNER), '0')
        self.assertEqual(sql(select_proofs, REPORTER), '0')
        self.assertEqual(sql(select_proofs, VIEWER), '2')
        self.assertEqual(sql("select set_config('request.jwt.claims','{\"aal\":\"aal1\"}',false); " +
                             select_proofs, VIEWER), '0')
        sql(f"delete from storage.objects where bucket_id='{BUCKET}'", REPORTER)
        self.assertEqual(sql(select_proofs, EDITOR), '2')

        listing = "select public.admin_instagram_username_reports()"
        sql(listing, REPORTER, fails=True)
        self.assertEqual(json.loads(sql(listing, VIEWER))[0]['screenshot'], screenshot)
        claim = "select public.add_instagram_account('EXAMPLE')"
        sql(claim, REPORTER, fails=True)
        approve = f"select public.admin_decide_instagram_username_report('{REPORT}',true)"
        sql(approve, VIEWER, fails=True)
        sql(approve, REPORTER, fails=True)
        sql(approve, EDITOR)
        sql(approve, EDITOR, fails=True)
        self.assertEqual(sql(select_proofs, EDITOR), '0')
        statuses = "select public.my_instagram_username_reports()"
        self.assertEqual(json.loads(sql(statuses, REPORTER))[0]['status'], 'approved')
        self.assertEqual(json.loads(sql(statuses, OWNER)), [])
        handles = 'select username from public.instagram_accounts order by username'
        self.assertEqual(sql(handles, OWNER), 'OtherHandle')
        self.assertEqual(sql("select count(*) from public.instagram_accounts where lower(username)='example'", role=None), '0')
        sql(claim, VIEWER, fails=True)
        sql(claim, OWNER, fails=True)
        sql(claim, REPORTER)
        self.assertEqual(sql(handles, REPORTER), 'EXAMPLE')
        self.assertEqual(sql(handles, OWNER), 'OtherHandle')
        self.assertEqual(json.loads(sql(statuses, REPORTER))[0]['status'], 'claimed')
        sql(claim, REPORTER, fails=True)
        sql(claim, OWNER, fails=True)
        sql(f"insert into public.instagram_accounts(user_id,username) values ('{OWNER}','example')",
            role=None, fails=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
