import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/admin_support_reference.dart';
import 'package:growth_circle/support_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('only complete reference lines are detected', () {
    expect(
      supportReferences(
        'Reference: 794401288687\n\nPlease help\nReference: RG1234567890',
      ),
      ['794401288687', 'RG1234567890'],
    );
    expect(
      supportReferences(
        'Reference: 7944012886879\nNot a Reference: 794401288687\nReference: xyz',
      ),
      isEmpty,
    );
  });

  for (final admin in [true, false]) {
    testWidgets('reference Check is limited to administrators: $admin', (
      tester,
    ) async {
      final calls = <Map<String, dynamic>>[];
      var tries = 0;
      final client = SupabaseClient(
        'https://example.test',
        'key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/support_messages')) {
            return http.Response(
              jsonEncode([
                {
                  'body': 'Reference: 794401288687\n\nPlease help',
                  'is_admin': false,
                  'created_at': '2026-11-19T00:00:00Z',
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          if (request.url.path.endsWith('/admin_support_reference_details')) {
            calls.add(jsonDecode(request.body) as Map<String, dynamic>);
            tries++;
            if (tries == 1) {
              return http.Response('error', 500, request: request);
            }
            return http.Response(
              jsonEncode([
                {
                  'kind': 'campaign',
                  'reference': '794401288687',
                  'details': {
                    'campaign_id': 'campaign-1',
                    'type': 'like',
                    'status': 'active',
                    'link': 'https://instagram.com/p/example/',
                    'requested': 10,
                    'remaining': 7,
                    'reward_per_task': 3,
                  },
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            'null',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: SupportConversation(
            client: client,
            id: 'ticket-1',
            subject: 'Help with campaign',
            open: true,
            admin: admin,
            canReply: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Reference: 794401288687'), findsOneWidget);
      if (admin) {
        expect(calls, isEmpty);
        await tester.tap(find.text('Check'));
        await tester.pumpAndSettle();
        expect(find.text('Unable to load reference details.'), findsOneWidget);
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(calls, [
          {'p_ticket': 'ticket-1', 'p_reference': '794401288687'},
          {'p_ticket': 'ticket-1', 'p_reference': '794401288687'},
        ]);
        expect(find.text('Campaign ID'), findsOneWidget);
        expect(find.text('campaign-1'), findsOneWidget);
        expect(find.text('Remaining tasks'), findsOneWidget);
        expect(find.text('7'), findsOneWidget);
      } else {
        expect(find.text('Check'), findsNothing);
        expect(calls, isEmpty);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      client.dispose();
    });
  }
  testWidgets('reference controls fit a narrow window with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final response = request.url.path.endsWith('/support_messages')
            ? [
                {
                  'body': 'Reference: 123456789012\n\nNeed help',
                  'is_admin': false,
                  'created_at': '2026-12-04T00:00:00Z',
                },
              ]
            : [
                {
                  'kind': 'transaction',
                  'reference': '123456789012',
                  'details': {
                    'transaction_id': 'tx-1',
                    'reason': 'transfer_sent',
                    'amount': -25,
                  },
                },
              ];
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: SupportConversation(
          client: client,
          id: 'ticket-1',
          subject: 'Help',
          open: true,
          admin: true,
          canReply: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(find.text('Transaction'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });
  testWidgets('missing reference shows a clear result', (tester) async {
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final response = request.url.path.endsWith('/support_messages')
            ? [
                {
                  'body': 'Reference: 123456789012',
                  'is_admin': false,
                  'created_at': '2026-12-04T00:00:00Z',
                },
              ]
            : [];
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SupportConversation(
          client: client,
          id: 'ticket',
          subject: 'Help',
          open: true,
          admin: true,
          canReply: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(
      find.text('No matching record is available for this chat.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });
  testWidgets('failed wallet payment displays its reason', (tester) async {
    final client = SupabaseClient(
      'https://example.test',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final response = request.url.path.endsWith('/support_messages')
            ? [
                {
                  'body': 'Reference: 123456789012',
                  'is_admin': false,
                  'created_at': '2026-12-04T00:00:00Z',
                },
              ]
            : [
                {
                  'kind': 'payment',
                  'reference': '123456789012',
                  'details': {
                    'payment_status': 'failure',
                    'failure_code': 'insufficient_balance',
                  },
                },
              ];
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SupportConversation(
          client: client,
          id: 'ticket',
          subject: 'Help',
          open: true,
          admin: true,
          canReply: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(find.text('Payment'), findsOneWidget);
    expect(find.text('Failure reason'), findsOneWidget);
    expect(find.text('insufficient_balance'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    client.dispose();
  });
}
