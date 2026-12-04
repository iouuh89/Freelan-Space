"""Support reference lookup authorization and ownership; disposable database only."""
from admin_test_support import enroll_test_admins, test_claims
import json
import subprocess
import sys
import unittest

DB=sys.argv[1]; sys.argv=sys.argv[:1]
EDITOR='74000000-0000-4000-8000-000000000001'
VIEWER='74000000-0000-4000-8000-000000000002'
OWNER='74000000-0000-4000-8000-000000000003'
OTHER='74000000-0000-4000-8000-000000000004'
CAMPAIGN='74000000-0000-4000-8000-000000000005'

def sql(query, uid=None, role='authenticated', fails=False):
    prefix = f'set role {role}; ' if role else ''
    if uid: prefix += f"select set_config('request.jwt.claim.sub','{uid}',false); "
    r=subprocess.run(['psql','-X','-qAt','-v','ON_ERROR_STOP=1','-d',DB,'-c',test_claims(prefix)+query],capture_output=True,text=True)
    if fails and r.returncode == 0: raise AssertionError('Unexpected success: '+query)
    if not fails and r.returncode: raise AssertionError(r.stderr)
    return (r.stdout.strip().splitlines() or [''])[-1]

class ReferenceDetails(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sql(f"insert into auth.users(id,email) values ('{EDITOR}','editor@example.test'),('{VIEWER}','viewer@example.test'),('{OWNER}','owner@example.test'),('{OTHER}','other@example.test'); insert into public.admin_members(user_id,role) values ('{EDITOR}','editor'),('{VIEWER}','viewer'); insert into public.campaigns(id,\"ownerId\",type,link,requested,remaining,status,reward_per_task,instagram_username,task_instructions) values ('{CAMPAIGN}','{OWNER}','like','https://instagram.com/p/example/',10,7,'active',3,'sample','Show the post');",role=None)
        enroll_test_admins(DB)

    def test_campaign_reference_is_scoped_to_message_and_ticket_owner(self):
        ref=sql(f"select order_id from public.campaigns where id='{CAMPAIGN}'",role=None)
        ticket=sql(f"select public.support_reference_ticket('campaign','{CAMPAIGN}','Please check')",OWNER)
        for admin in (EDITOR,VIEWER):
            result=json.loads(sql(f"select public.admin_support_reference_details('{ticket}','{ref}')",admin))
            self.assertEqual(len(result),1)
            self.assertEqual(result[0]['kind'],'campaign')
            self.assertEqual(result[0]['reference'],ref)
            self.assertEqual(result[0]['details']['campaign_id'],CAMPAIGN)
            self.assertEqual(result[0]['details']['requested'],10)
            self.assertEqual(result[0]['details']['remaining'],7)
            self.assertEqual(result[0]['details']['task_instructions'],'Show the post')
        sql(f"select public.admin_support_reference_details('{ticket}','{ref}')",OWNER,fails=True)
        sql(f"select set_config('request.jwt.claims','{{\"aal\":\"aal1\"}}',false); select public.admin_support_reference_details('{ticket}','{ref}')",VIEWER,fails=True)
        sql(f"select public.admin_support_reference_details('{ticket}','{ref}')",role='anon',fails=True)
        sql(f"select public.admin_support_reference_details('{ticket}','oops')",EDITOR,fails=True)
        self.assertEqual(sql(f"select public.admin_support_reference_details('{ticket}','123456789012')",EDITOR),'[]')
        other_ticket=sql(f"select public.support_create_ticket('Help', 'Reference: {ref}')",OTHER)
        self.assertEqual(sql(f"select public.admin_support_reference_details('{other_ticket}','{ref}')",EDITOR),'[]')
        tab_line=sql(f"select public.support_create_ticket('Help', E'\\tReference: \\t{ref}\\t')",OWNER)
        self.assertEqual(len(json.loads(sql(f"select public.admin_support_reference_details('{tab_line}','{ref}')",VIEWER))),1)
        bad_line=sql(f"select public.support_create_ticket('Help', 'Reference: {ref}9')",OWNER)
        self.assertEqual(sql(f"select public.admin_support_reference_details('{bad_line}','{ref}')",VIEWER),'[]')

    def test_transaction_reference_returns_only_ticket_owner_ledger(self):
        transfer=sql(f"insert into public.wallet_transfers(sender_id,recipient_id,recipient_wallet,request_id,amount) values ('{OWNER}','{OTHER}','1234567891',gen_random_uuid(),25) returning id",role=None)
        ref=sql(f"select reference_id from public.wallet_transfers where id='{transfer}'",role=None)
        ledger=sql(f"insert into public.coin_ledger(user_id,amount,reason,transfer_id) values ('{OWNER}',-25,'transfer_sent','{transfer}') returning id",role=None)
        sql(f"insert into public.coin_ledger(user_id,amount,reason,transfer_id) values ('{OTHER}',25,'transfer_received','{transfer}')",role=None)
        ticket=sql(f"select public.support_reference_ticket('transaction','{ledger}','Where did it go?')",OWNER)
        result=json.loads(sql(f"select public.admin_support_reference_details('{ticket}','{ref}')",VIEWER))
        self.assertEqual(len(result),1)
        self.assertEqual(result[0]['kind'],'transaction')
        self.assertEqual(result[0]['details']['transaction_id'],ledger)
        self.assertEqual(result[0]['details']['amount'],-25)
        self.assertEqual(result[0]['details']['transfer_recipient_id'],OTHER)
        self.assertEqual(result[0]['details']['transfer_recipient_wallet'],'1234567891')
        bonus=sql(f"insert into public.coin_ledger(user_id,amount,reason) values ('{OWNER}',5,'welcome') returning id",role=None)
        bonus_ref=sql(f"select reference_id from public.coin_ledger where id='{bonus}'",role=None)
        bonus_ticket=sql(f"select public.support_reference_ticket('transaction','{bonus}','Question')",OWNER)
        self.assertEqual(json.loads(sql(f"select public.admin_support_reference_details('{bonus_ticket}','{bonus_ref}')",EDITOR))[0]['details']['amount'],5)
        failed_ref=sql("select growth_internal.allocate_reference('payment')",role=None)
        sql(f"insert into growth_internal.wallet_payment_results(reference_id,sender_id,request_id,recipient_wallet,recipient_name,amount,status,failure_code) values ('{failed_ref}','{OWNER}',gen_random_uuid(),'1234567891','Recipient',10,'failure','insufficient_balance')",role=None)
        failed_ticket=sql(f"select public.support_create_ticket('Payment help','Reference: {failed_ref}')",OWNER)
        failed=json.loads(sql(f"select public.admin_support_reference_details('{failed_ticket}','{failed_ref}')",VIEWER))
        self.assertEqual(len(failed),1)
        self.assertEqual(failed[0]['kind'],'payment')
        self.assertEqual(failed[0]['details']['failure_code'],'insufficient_balance')
        other_ticket=sql(f"select public.support_create_ticket('Help','Reference: {failed_ref}')",OTHER)
        self.assertEqual(sql(f"select public.admin_support_reference_details('{other_ticket}','{failed_ref}')",EDITOR),'[]')

if __name__=='__main__': unittest.main(verbosity=2)
