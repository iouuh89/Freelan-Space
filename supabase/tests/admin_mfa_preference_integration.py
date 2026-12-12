"""Per-admin MFA preference, verified against a disposable database only."""
import subprocess
import sys
import unittest

DB = sys.argv[1]
sys.argv = sys.argv[:1]
A = '97000000-0000-4000-8000-000000000011'
B = '97000000-0000-4000-8000-000000000012'
U = '97000000-0000-4000-8000-000000000013'


def sql(query, uid=None, aal='aal1', role='authenticated', fail=False):
    prefix = '' if role == 'owner' else f'set role {role}; '
    if uid:
        prefix += (f"select set_config('request.jwt.claim.sub','{uid}',false); "
                   f"select set_config('request.jwt.claims','{{\"aal\":\"{aal}\"}}',false); ")
    result = subprocess.run(['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1',
                             '-d', DB, '-c', prefix + query], text=True, capture_output=True)
    if fail:
        assert result.returncode != 0, query
    else:
        assert result.returncode == 0, result.stderr
    return (result.stdout.strip().splitlines() or [''])[-1]


class AdminMfaPreference(unittest.TestCase):
    def test_preference_is_private_and_requires_verified_mfa_to_change(self):
        sql(f"""insert into auth.users(id) values ('{A}'), ('{B}'), ('{U}');
          insert into public.admin_members(user_id,role) values ('{A}','editor'), ('{B}','viewer');
          insert into auth.mfa_factors(id,user_id,status) values
            (gen_random_uuid(),'{A}','verified'), (gen_random_uuid(),'{B}','verified');""", role='owner')
        self.assertEqual(sql('select public.admin_mfa_required()', A), 't')
        sql('select public.admin_workspace_role()', A, fail=True)
        sql('select public.admin_set_mfa_required(false)', A, fail=True)
        sql('select public.admin_set_mfa_required(false)', U, aal='aal2', fail=True)
        sql('select public.admin_mfa_required()', role='anon', fail=True)
        sql('select * from growth_internal.admin_mfa_preferences', A, fail=True)
        sql('select public.admin_set_mfa_required(null)', A, aal='aal2', fail=True)
        sql('select public.admin_set_mfa_required(false)', A, aal='aal2')
        self.assertEqual(sql('select public.admin_mfa_required()', A), 'f')
        self.assertEqual(sql('select public.admin_workspace_role()', A), 'editor')
        self.assertEqual(sql('select public.app_release_admin()', A), 't')
        self.assertEqual(sql('select public.admin_mfa_required()', B), 't')
        sql('select public.admin_workspace_role()', B, fail=True)
        self.assertEqual(sql('select public.app_release_admin()', B), 'f')
        sql('select public.admin_set_mfa_required(true)', A, fail=True)
        sql('select public.admin_set_mfa_required(true)', A, aal='aal2')
        sql('select public.admin_workspace_role()', A, fail=True)
        self.assertEqual(sql('select public.admin_workspace_role()', A, aal='aal2'), 'editor')
        self.assertEqual(sql("select count(*) from growth_internal.admin_operations_audit where action='Administrator MFA requirement'", role='owner'), '2')
        sql(f"insert into public.user_access(user_id,blocked) values ('{A}', true)", role='owner')
        sql('select public.admin_mfa_required()', A, aal='aal2', fail=True)
        sql('select public.admin_set_mfa_required(false)', A, aal='aal2', fail=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
