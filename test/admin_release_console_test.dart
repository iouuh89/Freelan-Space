import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/admin_app_releases.dart';
import 'package:growth_circle/admin_referral_download.dart';
import 'package:growth_circle/referral_download.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('dashboard, search and audit use their server results', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final queries = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.test',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        dynamic rows = [];
        if (request.url.path.endsWith('admin_release_dashboard')) {
          rows = [
            {
              'version_name': '2.0',
              'version_code': 20,
              'target_user_id': null,
              'audience_count': 5,
              'updated_count': 3,
            },
          ];
        }
        if (request.url.path.endsWith('admin_release_audit')) {
          rows = [
            {
              'event_at': '2026-12-01',
              'actor': 'admin@example.test',
              'action': 'App release published',
              'details': '2.0',
            },
          ];
        }
        if (request.url.path.endsWith('admin_release_history_search')) {
          queries.add(jsonDecode(request.body) as Map<String, dynamic>);
        }
        return http.Response(
          jsonEncode(rows),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: AdminAppReleasesPage(client: client, canEdit: false)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('release_nav_dashboard')));
    await tester.tap(find.byKey(const Key('release_nav_dashboard')));
    await tester.pumpAndSettle();
    expect(find.text('3 / 5'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('release_nav_audit')));
    await tester.tap(find.byKey(const Key('release_nav_audit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('admin@example.test'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('release_nav_history')));
    await tester.tap(find.byKey(const Key('release_nav_history')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Version or build'),
      '2.0',
    );
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(queries.last['p_query'], '2.0');
    expect(queries.last['p_offset'], 0);
    await tester.pumpWidget(const SizedBox());
    client.dispose();
  });

  testWidgets('referral copy uses the saved link, not an unsaved draft', (
    tester,
  ) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final client = SupabaseClient(
      'https://example.test',
      'test',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (r) async => http.Response(
          jsonEncode([
            {'url': 'https://example.test/app.apk'},
          ]),
          200,
          request: r,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminReferralDownloadCard(
            gateway: ReferralDownloadGateway(client),
            canEdit: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'https://example.test/draft.apk',
    );
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(copied, 'https://example.test/app.apk');
    await tester.pumpWidget(const SizedBox());
    client.dispose();
  });
}
