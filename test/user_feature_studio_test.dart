import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/admin_feature_studio.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('bulk changes require confirmation and send selected keys', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? request;
    var refreshes = 0;
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        if (r.url.path.endsWith('/admin_bulk_user_features')) {
          request = jsonDecode(r.body) as Map<String, dynamic>;
        }
        return http.Response(
          'null',
          200,
          headers: {'content-type': 'application/json'},
          request: r,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminFeatureStudio(
            client: client,
            names: const {
              'task_search': 'Task search',
              'coin_goal': 'Coin goal',
            },
            canEdit: true,
            onChanged: () async {
              refreshes++;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Bulk controls'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Task search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disable selected'));
    await tester.pumpAndSettle();
    expect(request, isNull);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(request, {
      'p_keys': ['task_search'],
      'p_enabled': false,
    });
    expect(refreshes, 1);
    expect(find.text('Features updated.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });

  testWidgets(
    'usage distinguishes untracked features and viewers cannot edit',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = SupabaseClient(
        'https://example.test',
        'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((r) async {
          final body = r.url.path.endsWith('/admin_user_feature_usage')
              ? jsonEncode([
                  {'feature_key': 'coin_summary', 'tracked': true, 'users': 3},
                  {'feature_key': 'task_search', 'tracked': false, 'users': 0},
                ])
              : 'null';
          return http.Response(
            body,
            200,
            headers: {'content-type': 'application/json'},
            request: r,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminFeatureStudio(
              client: client,
              names: const {
                'coin_summary': 'Weekly summary',
                'task_search': 'Task search',
              },
              canEdit: false,
              onChanged: () async {},
            ),
          ),
        ),
      );
      await tester.tap(find.text('Usage report'));
      await tester.pumpAndSettle();
      expect(find.text('3 users'), findsOneWidget);
      expect(find.text('Not tracked'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bulk controls'));
      await tester.pumpAndSettle();
      expect(find.text('View-only access.'), findsOneWidget);
      expect(find.text('Enable selected'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      client.dispose();
    },
  );
  testWidgets('audience changes require an explicit selection', (tester) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? changed;
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        Object? response;
        if (r.url.path.endsWith('/admin_user_feature_audiences')) {
          response = [
            {'feature_key': 'task_search', 'audience': 'new_30_days'},
          ];
        }
        if (r.url.path.endsWith('/admin_set_user_feature_audience')) {
          changed = jsonDecode(r.body) as Map<String, dynamic>;
        }
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
          request: r,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminFeatureStudio(
            client: client,
            names: const {'task_search': 'Task search'},
            canEdit: true,
            onChanged: () async {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Audience'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save audience'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('New users (30 days)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All users').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save audience'));
    await tester.pumpAndSettle();
    expect(changed, {'p_key': 'task_search', 'p_audience': 'all'});
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });
  testWidgets('feature details show related settings', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showUserFeatureDetails(
                context,
                'daily_bonus',
                'Daily check-in bonus',
                'Rewards & wallet',
              ),
              child: const Text('Details'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    expect(find.text('Enables the daily check-in reward.'), findsOneWidget);
    expect(find.text('Related control: Reward amounts'), findsOneWidget);
  });

  testWidgets('snapshot restore waits for confirmation', (tester) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? restored;
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) async {
        Object? response;
        if (r.url.path.endsWith('/admin_user_feature_snapshots')) {
          response = [
            {
              'id': 'snapshot-1',
              'name': 'Baseline',
              'created_at': '2026-12-04T00:00:00Z',
            },
          ];
        }
        if (r.url.path.endsWith('/admin_restore_user_feature_snapshot')) {
          restored = jsonDecode(r.body) as Map<String, dynamic>;
        }
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
          request: r,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminFeatureStudio(
            client: client,
            names: const {'task_search': 'Task search'},
            canEdit: true,
            onChanged: () async {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Snapshots'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Restore snapshot'));
    await tester.pumpAndSettle();
    expect(restored, isNull);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(restored, {'p_id': 'snapshot-1'});
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });
  testWidgets('history displays audience changes', (tester) async {
    tester.view.physicalSize = const Size(1100, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (r) async => http.Response(
          jsonEncode([
            {
              'feature_key': 'task_search',
              'change_kind': 'audience',
              'old_audience': 'all',
              'new_audience': 'new_30_days',
              'actor_id': 'editor',
              'source': 'manual',
              'changed_at': '2026-12-04T00:00:00Z',
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
          request: r,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminFeatureStudio(
            client: client,
            names: const {'task_search': 'Task search'},
            canEdit: false,
            onChanged: () async {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Change history'));
    await tester.pumpAndSettle();
    expect(find.textContaining('all → new_30_days'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });
}
