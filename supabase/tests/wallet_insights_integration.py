"""Exercise wallet insight RPCs with synthetic data in a disposable DB."""
import json
import subprocess
import sys
import uuid
from admin_test_support import enroll_test_admins, test_claims

DB = sys.argv[1]
editor, viewer, member, other = [str(uuid.uuid4()) for _ in range(4)]

def sql(query, user=None, fails=False):
    prefix = '' if user is None else f"set role authenticated; select set_config('request.jwt.claim.sub','{user}',false);"
    result = subprocess.run(['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-d', DB, '-c', test_claims(prefix) + query], capture_output=True, text=True)
    if fails:
        assert result.returncode != 0, query
    else:
        assert result.returncode == 0, result.stderr
    return (result.stdout.strip().splitlines() or [''])[-1]

sql(f"insert into auth.users(id,email,raw_user_meta_data) values ('{editor}','editor@example.test','{{}}'),('{viewer}','viewer@example.test','{{}}'),('{member}','member@example.test','{{\"full_name\":\"Alice\"}}'),('{other}','other@example.test','{{\"full_name\":\"Bob\"}}'); insert into public.admin_members(user_id,role) values ('{editor}','editor'),('{viewer}','viewer');")
enroll_test_admins(DB)
sql(f"insert into public.wallets(id,balance) values ('{member}',2000),('{other}',50); update public.wallets set is_active=false where id='{other}'")
wallet = sql(f"select wallet_number from public.wallets where id='{member}'")
request = str(uuid.uuid4())
sql(f"select public.admin_wallet_operate('{request}','{member}','hold',100,'Hold review',null,null)", editor)
sql(f"update growth_internal.wallet_operations set created_at=now()-interval '9 days' where request_id='{request}'")
receipt = json.loads(sql(f"select public.admin_wallet_operate('{uuid.uuid4()}','{member}','add',1200,'Large credit',null,null)", editor))

assert sql("select count(*) from public.admin_wallets_filtered('', 'inactive')", viewer) == '1'
assert sql("select count(*) from public.admin_wallets_filtered('', 'active', 100, 4000, true)", viewer) == '1'
assert sql("select count(*) from public.admin_wallets_filtered('', 'active', 3300, null, false)", viewer) == '0'
assert sql(f"select user_id from public.admin_wallets_filtered('{wallet}')", viewer) == member
assert sql(f"select user_id from public.admin_wallets_filtered('ignored','active',null,null,false,0,50,'{member}')", viewer) == member
assert sql(f"select count(*) from public.admin_wallets_filtered('ignored','inactive',null,null,false,0,50,'{member}')", viewer) == '0' 
sql("select count(*) from public.admin_wallets_filtered('', 'all', 100, 50)", viewer, fails=True)
sql("select * from public.admin_wallets_filtered()", member, fails=True)
sql("set role anon; select * from public.admin_wallets_filtered()", fails=True)
summary = json.loads(sql('select public.admin_wallet_insights()', viewer))
assert (summary['wallet_count'], summary['total'], summary['available'], summary['held']) == (2, 3250, 3150, 100)
assert len(summary['large_entries']) == 1 and summary['large_entries'][0]['amount'] == 1200
assert len(summary['long_holds']) == 1 and summary['long_holds'][0]['wallet_number'] == wallet
sql('select public.admin_wallet_insights()', member, fails=True)
sql("with users as (insert into auth.users(id,raw_user_meta_data) select gen_random_uuid(), jsonb_build_object('full_name','Fixture '||n) from generate_series(1,51) n returning id) insert into public.wallets(id,balance,is_active) select id,10,false from users")
assert sql("select count(*) from public.admin_wallets_filtered('', 'inactive', null, null, false, 50, 50)", viewer) == '2'
assert sql("select count(*) from public.admin_wallets_filtered('', 'active', null, null, false, 0, 50)", viewer) == '1'

assert sql(f"select count(*) from public.admin_wallet_history_filtered('{member}',0,'add','editor@example.test','{receipt['reference']}',current_date,current_date)", viewer) == '1'
assert sql(f"select count(*) from public.admin_wallet_history_filtered('{member}',0,'hold','editor@example.test','',current_date,current_date)", viewer) == '0'
sql(f"select * from public.admin_wallet_history_filtered('{member}',0,'','','',current_date,current_date-1)", viewer, fails=True)
sql(f"select * from public.admin_wallet_history_filtered('{member}')", member, fails=True)
# A partial release does not reset the continuous held-balance signal; a full release does.
sql(f"select public.admin_wallet_operate('{uuid.uuid4()}','{member}','release',50,'Partial',null,null)", editor)
assert len(json.loads(sql('select public.admin_wallet_insights()', viewer))['long_holds']) == 1
sql(f"select public.admin_wallet_operate('{uuid.uuid4()}','{member}','release',50,'Full',null,null)", editor)
sql(f"select public.admin_wallet_operate('{uuid.uuid4()}','{member}','hold',10,'New hold',null,null)", editor)
assert json.loads(sql('select public.admin_wallet_insights()', viewer))['long_holds'] == []
print('PASS: wallet filters, global totals, history filters, alert signals and admin access')
