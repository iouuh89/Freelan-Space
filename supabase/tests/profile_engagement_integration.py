"""Approved profile counts and isolation on a disposable local database."""
import json
import subprocess
import sys
import unittest

from admin_test_support import test_claims

DB = sys.argv[1]
sys.argv = sys.argv[:1]
OWNER = '81000000-0000-4000-8000-000000000001'
USER = '81000000-0000-4000-8000-000000000002'
OTHER = '81000000-0000-4000-8000-000000000003'


def sql(query, uid=None, role='authenticated', fail=False):
    prefix = f"set role {role}; " if role != 'owner' else ''
    if uid:
        prefix += f"select set_config('request.jwt.claim.sub','{uid}',false); "
    result = subprocess.run(
        ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-d', DB,
         '-c', test_claims(prefix) + query], capture_output=True, text=True,
    )
    if fail:
        if result.returncode == 0:
            raise AssertionError('Unexpected success')
    elif result.returncode:
        raise AssertionError(result.stderr)
    return (result.stdout.strip().splitlines() or [''])[-1]


class ProfileEngagement(unittest.TestCase):
    def test_counts_are_approved_and_private(self):
        sql(f"""
          insert into auth.users(id,email) values
            ('{OWNER}','owner@example.test'), ('{USER}','user@example.test'),
            ('{OTHER}','other@example.test');
          insert into public.campaigns(id,"ownerId",type,link,status,requested,remaining,reward_per_task)
          select ('82000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid,
            '{OWNER}', kind, 'https://instagram.com/p/test/', 'active', 3, 3, 1
          from (values (1,'follow'),(2,'comment'),(3,'like'),(4,'share')) t(n,kind);
          insert into public.submission_history(submission_id,campaign_id,user_id,status,submitted_at)
          select gen_random_uuid(), id, '{USER}', 'approved', now() from public.campaigns;
          insert into public.submission_history(submission_id,campaign_id,user_id,status,submitted_at)
          select gen_random_uuid(), id, '{USER}', 'pending', now() from public.campaigns;
          insert into public.submission_history(submission_id,campaign_id,user_id,status,submitted_at)
          select gen_random_uuid(), id, '{OTHER}', 'approved', now() from public.campaigns where type='follow';
        """, role='owner')
        self.assertEqual(json.loads(sql('select public.profile_engagement_counts()', USER)),
                         {'follow': 1, 'comment': 1, 'like': 1, 'share': 1})
        self.assertEqual(json.loads(sql('select public.profile_engagement_counts()', OTHER)),
                         {'follow': 1, 'comment': 0, 'like': 0, 'share': 0})
        sql('select public.profile_engagement_counts()', role='anon', fail=True)
        sql(f"insert into public.user_access(user_id,blocked) values ('{USER}',true) on conflict (user_id) do update set blocked=true", role='owner')
        sql('select public.profile_engagement_counts()', USER, fail=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
