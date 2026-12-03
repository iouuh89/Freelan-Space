import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/admin_notifications.dart';

class CampaignGateway
    implements
        AdminNotificationGateway,
        AdvancedAdminNotificationGateway,
        NotificationAudienceRulesGateway,
        NotificationMediaGateway {
  final calls = <Map<String, dynamic>>[];
  final saved = <Map<String, dynamic>>[];
  bool fail = false;
  final historyItems = <Map<String, dynamic>>[];
  String? cancelled, replaced;
  @override
  Future<List<Map<String, dynamic>>> search(String query, int offset) async => [
    {
      'id': 'b',
      'email': 'bob@example.test',
      'display_name': 'Bob',
      'public_id': '12345678',
    },
  ];
  @override
  Future<Map<String, dynamic>> pushReadiness(String? target) async => {
    'devices': 1,
    'users_with_devices': 1,
  };
  @override
  Future<int> send(
    String requestId,
    String? target,
    String title,
    String body, {
    bool inApp = true,
    bool push = true,
  }) async => throw StateError('legacy send called');
  @override
  Future<Map<String, dynamic>> audienceStats(
    String audience,
    List<String> users,
  ) async => {
    'users': users.length,
    'users_with_devices': users.length,
    'devices': users.length,
  };
  @override
  Future<Map<String, dynamic>> audienceStatsWithRules(
    Map<String, dynamic> payload,
  ) async => {
    'users': (payload['users'] as List).length,
    'users_with_devices': 1,
    'devices': 1,
  };
  @override
  Future<Map<String, dynamic>> replaceScheduled(
    String id,
    String requestId,
    Map<String, dynamic> payload,
    DateTime schedule,
  ) async {
    replaced = id;
    return submitCampaign(requestId, payload, schedule);
  }

  @override
  Future<String> uploadNotificationImage(Uint8List bytes, String mime) async =>
      '00000000-0000-4000-8000-000000000001.png';
  @override
  String notificationImageUrl(String path) => 'https://example.test/$path';
  @override
  Future<Map<String, dynamic>> submitCampaign(
    String requestId,
    Map<String, dynamic> payload,
    DateTime? schedule,
  ) async {
    calls.add({'request': requestId, 'payload': payload, 'schedule': schedule});
    if (fail) throw StateError('response lost');
    return {'recipients': 2, 'status': 'sent'};
  }

  @override
  Future<List<Map<String, dynamic>>> history() async => historyItems;
  @override
  Future<void> cancelCampaign(String id) async {
    cancelled = id;
    historyItems.clear();
  }

  @override
  Future<List<Map<String, dynamic>>> savedItems(String kind) async =>
      saved.where((item) => item['kind'] == kind).toList();
  @override
  Future<void> saveItem(
    String? id,
    String kind,
    String name,
    Map<String, dynamic> payload,
  ) async {
    saved.add({'id': 'saved', 'name': name, 'kind': kind, 'payload': payload});
  }

  @override
  Future<void> deleteItem(String id) async =>
      saved.removeWhere((item) => item['id'] == id);
}

Future<void> visible(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> mainSend(WidgetTester tester) async {
  await visible(tester, find.byKey(const Key('submit_notification')));
  await tester.tap(find.byKey(const Key('submit_notification')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Send').last);
  await tester.pumpAndSettle();
}

void main() {
  test('CSV quotes text and prevents spreadsheet formulas', () {
    final csv = notificationHistoryCsv([
      {
        'payload': {
          'channel': 'in_app',
          'audience': 'all',
          'translations': {
            'en': {'title': '=1+1', 'body': 'A, "quoted"'},
          },
        },
        'status': 'sent',
      },
    ]);
    expect(csv, contains('"\'=1+1"'));
    expect(csv, contains('"A, ""quoted"""'));
  });

  testWidgets(
    'multiple recipients, translations and action reach the campaign and retry unchanged',
    (tester) async {
      final api = CampaignGateway()..fail = true;
      await tester.pumpWidget(
        MaterialApp(
          home: AdminSendNotificationPage(
            gateway: api,
            canEdit: true,
            channel: AdminNotificationChannel.push,
            initialRecipient: const {'id': 'a', 'email': 'alice@example.test'},
          ),
        ),
      );
      await visible(tester, find.byKey(const Key('notification_user_search')));
      await tester.enterText(
        find.byKey(const Key('notification_user_search')),
        'Bob',
      );
      await visible(tester, find.byTooltip('Search'));
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await visible(tester, find.widgetWithText(ListTile, 'Bob'));
      await tester.tap(find.widgetWithText(ListTile, 'Bob'));
      await visible(tester, find.byKey(const Key('notification_title')));
      await tester.enterText(
        find.byKey(const Key('notification_title')),
        'Hello',
      );
      await tester.enterText(
        find.byKey(const Key('notification_body')),
        'Message',
      );
      await visible(tester, find.text('Message in other languages'));
      await tester.tap(find.text('Message in other languages'));
      await tester.pumpAndSettle();
      await visible(tester, find.byKey(const Key('notification_ml_title')));
      await tester.enterText(
        find.byKey(const Key('notification_ml_title')),
        'Namaskaram',
      );
      await tester.enterText(
        find.byKey(const Key('notification_ml_body')),
        'Message ml',
      );
      await visible(tester, find.byKey(const ValueKey('notification_action_')));
      await tester.tap(find.byKey(const ValueKey('notification_action_')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasks').last);
      await tester.pumpAndSettle();
      await mainSend(tester);
      final payload = api.calls.single['payload'] as Map;
      expect(payload['channel'], 'push');
      expect(payload['users'], ['a', 'b']);
      expect(payload['action'], 'tasks');
      expect((payload['translations'] as Map)['ml']['title'], 'Namaskaram');
      expect(
        find.textContaining('Could not confirm the request'),
        findsOneWidget,
      );
      api.fail = false;
      await mainSend(tester);
      expect(api.calls[1]['request'], api.calls[0]['request']);
    },
  );

  testWidgets('test send targets one user and retains the composer', (
    tester,
  ) async {
    final api = CampaignGateway();
    await tester.pumpWidget(
      MaterialApp(home: AdminSendNotificationPage(gateway: api, canEdit: true)),
    );
    await visible(tester, find.byKey(const Key('notification_title')));
    await tester.enterText(
      find.byKey(const Key('notification_title')),
      'Preview title',
    );
    await tester.enterText(
      find.byKey(const Key('notification_body')),
      'Preview message',
    );
    await visible(tester, find.text('Send test'));
    await tester.tap(find.text('Send test'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Name, email or user ID').last,
      'Bob',
    );
    await tester.tap(find.byTooltip('Search test recipient'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Bob').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('bob@example.test'), findsOneWidget);
    await tester.tap(find.text('Send').last);
    await tester.pumpAndSettle();
    final payload = api.calls.single['payload'] as Map;
    expect(payload['audience'], 'selected');
    expect(payload['users'], ['b']);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('notification_title')))
          .controller!
          .text,
      'Preview title',
    );
  });

  testWidgets(
    'history shows delivery counts and lets an editor cancel a schedule',
    (tester) async {
      final api = CampaignGateway()
        ..historyItems.add({
          'id': 'campaign-1',
          'status': 'scheduled',
          'scheduled_at': '2026-12-12T10:00:00Z',
          'recipient_count': null,
          'recipient_details': [
            {'id': 'user-a', 'email': 'alice@example.test'},
          ],
          'queued': 0,
          'sent': 0,
          'failed': 0,
          'payload': {
            'channel': 'push',
            'audience': 'selected',
            'users': ['user-a'],
            'translations': {
              'en': {'title': 'Scheduled news', 'body': 'Details'},
            },
          },
        });
      await tester.pumpWidget(
        MaterialApp(
          home: AdminSendNotificationPage(gateway: api, canEdit: true),
        ),
      );
      await tester.tap(find.text('Notification history & delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Scheduled news'), findsOneWidget);
      expect(find.textContaining('Queued: 0'), findsOneWidget);
      expect(find.textContaining('alice@example.test'), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel schedule'));
      await tester.pumpAndSettle();
      expect(api.cancelled, 'campaign-1');
      expect(find.text('No campaign history yet.'), findsOneWidget);
    },
  );

  testWidgets(
    'history search filters titles and scheduled items can be edited',
    (tester) async {
      final api = CampaignGateway()
        ..historyItems.addAll([
          {
            'id': 'edit-1',
            'status': 'scheduled',
            'scheduled_at': DateTime.now()
                .add(const Duration(days: 2))
                .toUtc()
                .toIso8601String(),
            'recipient_count': null,
            'queued': 0,
            'sent': 0,
            'failed': 0,
            'recipient_details': [
              {'id': 'a', 'email': 'alice@example.test'},
            ],
            'payload': {
              'channel': 'in_app',
              'audience': 'selected',
              'users': ['a'],
              'action': '',
              'translations': {
                'en': {'title': 'Scheduled news', 'body': 'Details'},
              },
            },
          },
          {
            'id': 'other',
            'status': 'sent',
            'scheduled_at': '2026-12-01',
            'payload': {
              'channel': 'push',
              'audience': 'all',
              'users': [],
              'translations': {
                'en': {'title': 'Another', 'body': 'Other'},
              },
            },
          },
        ]);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminSendNotificationPage(gateway: api, canEdit: true),
        ),
      );
      await tester.tap(find.text('Notification history & delivery'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('notification_history_search')),
        'Scheduled',
      );
      await tester.pumpAndSettle();
      expect(find.text('Another'), findsNothing);
      await tester.tap(find.byTooltip('Edit schedule'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('notification_title')))
            .controller!
            .text,
        'Scheduled news',
      );
      await visible(tester, find.byKey(const Key('submit_notification')));
      await tester.tap(find.byKey(const Key('submit_notification')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Schedule').last);
      await tester.pumpAndSettle();
      expect(api.replaced, 'edit-1');
    },
  );

  testWidgets('recurring message requires a selected schedule', (tester) async {
    final api = CampaignGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: AdminSendNotificationPage(
          gateway: api,
          canEdit: true,
          initialRecipient: const {'id': 'a', 'email': 'alice@example.test'},
        ),
      ),
    );
    await visible(tester, find.byKey(const ValueKey('recurrence_none')));
    await tester.tap(find.byKey(const ValueKey('recurrence_none')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily').last);
    await tester.pumpAndSettle();
    await visible(tester, find.byKey(const Key('submit_notification')));
    await tester.tap(find.byKey(const Key('submit_notification')));
    await tester.pumpAndSettle();
    expect(
      find.text('Choose a schedule before setting a recurrence.'),
      findsOneWidget,
    );
    expect(api.calls, isEmpty);
  });

  testWidgets('draft saves and restores the message', (tester) async {
    final api = CampaignGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: AdminSendNotificationPage(
          gateway: api,
          canEdit: true,
          initialRecipient: const {'id': 'a', 'email': 'alice@example.test'},
        ),
      ),
    );
    await visible(tester, find.byKey(const Key('notification_title')));
    await tester.enterText(
      find.byKey(const Key('notification_title')),
      'Draft heading',
    );
    await tester.enterText(
      find.byKey(const Key('notification_body')),
      'Draft message',
    );
    await visible(tester, find.text('Save draft'));
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'My draft');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await visible(tester, find.byKey(const Key('notification_title')));
    await tester.enterText(
      find.byKey(const Key('notification_title')),
      'Different',
    );
    await visible(tester, find.text('Open drafts'));
    await tester.tap(find.text('Open drafts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My draft'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('notification_title')))
          .controller!
          .text,
      'Draft heading',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('notification_body')))
          .controller!
          .text,
      'Draft message',
    );
  });
}
