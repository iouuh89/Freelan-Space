"""Disposable database coverage for scoped rollout, metrics and audit access."""
import app_updates_integration as base
import unittest

sql = base.sql
EDITOR, VIEWER, USER = base.EDITOR, base.VIEWER, base.USER
OTHER = '92000000-0000-4000-8000-000000000004'

class ReleaseConsole(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        base.Updates.setUpClass()
        sql(f"insert into auth.users(id) values('{OTHER}')")
        sql('select public.initialize_wallet()', OTHER)

    def test_isolation_rollout_metrics_and_audit(self):
        path = '12345678-1234-1234-1234-000000000020.apk'
        publish = f"select public.publish_r2_app_release_scoped('{EDITOR}',20,'2.0','{path}','{'a'*64}',100,'notes','https://updates.example.test/{path}','{USER}')"
        release = sql('set role service_role; ' + publish)
        add = f"select public.admin_add_release_recipient('{release}','{OTHER}')"
        sql(add, USER, fails=True)
        sql(add, VIEWER, fails=True)
        self.assertEqual(sql('select count(*) from public.app_releases', OTHER), '0')
        sql(add, EDITOR)
        sql(add, EDITOR)
        self.assertEqual(sql('select count(*) from public.app_releases', OTHER), '1')
        self.assertEqual(sql('select count(*) from public.app_releases', VIEWER), '0')
        self.assertEqual(sql(f"select count(*) from public.notifications where release_id='{release}'", OTHER), '1')
        sql('select public.report_app_version(20)', OTHER)
        self.assertEqual(sql('select audience_count || \'/\' || updated_count from public.admin_release_dashboard()', VIEWER), '2/1')
        self.assertEqual(sql("select count(*) from public.admin_release_history_search('2.0','targeted')", VIEWER), '1')
        self.assertEqual(sql("select count(*) from public.admin_release_history_search('2.0','global')", VIEWER), '0')
        self.assertEqual(sql("select count(*) from public.admin_release_history_search('20','targeted',current_date,current_date,0)", VIEWER), '1')
        self.assertEqual(sql("select count(*) from public.admin_release_history_search('20','targeted',current_date-2,current_date-1,0)", VIEWER), '0')
        sql("select * from public.admin_release_history_search('','invalid')", VIEWER, fails=True)
        sql('select * from public.admin_release_dashboard()', USER, fails=True)
        sql('select * from public.admin_release_audit()', USER, fails=True)
        self.assertEqual(sql("select count(*) from public.admin_release_audit() where action='Release recipient added'", VIEWER), '1')
        sql(f"select public.admin_promote_app_release('{release}')", EDITOR)
        self.assertEqual(sql(f"select count(*) from public.notifications where release_id='{release}'", OTHER), '1')
        self.assertEqual(sql('select audience_count from public.admin_release_dashboard()', VIEWER), '4')
        sql(add, EDITOR, fails=True)
        older = sql('set role service_role; ' + publish.replace(',20,', ',21,').replace('000000000020.apk', '000000000021.apk'))
        sql('set role service_role; ' + publish.replace(',20,', ',22,').replace('000000000020.apk', '000000000022.apk').replace(f"'{USER}')", 'null)'))
        sql(f"select public.admin_add_release_recipient('{older}','{OTHER}')", EDITOR, fails=True)
        self.assertEqual(sql(f"select count(*) from public.app_releases where id='{older}'", OTHER), '0')

if __name__ == '__main__': unittest.main()
