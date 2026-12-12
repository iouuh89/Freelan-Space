import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/admin_operations.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('switch verifies MFA in both directions and keeps the factor', (
    tester,
  ) async {
    var required = true;
    final calls = <http.Request>[];
    final session = {
      'access_token': 'synthetic-access',
      'refresh_token': 'synthetic-refresh',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': 'synthetic-admin',
        'aud': 'authenticated',
        'email': 'admin@example.test',
        'created_at': '2026-11-11T00:00:00Z',
        'app_metadata': {},
        'user_metadata': {},
        'factors': [
          {
            'id': 'factor',
            'factor_type': 'totp',
            'status': 'verified',
            'created_at': '2026-11-11T00:00:00Z',
            'updated_at': '2026-11-11T00:00:00Z',
          },
        ],
      },
    };
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://example.test',
        'synthetic',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          calls.add(request);
          final path = request.url.path;
          Object? body = session;
          if (path.endsWith('/admin_mfa_required')) {
            body = required;
          } else if (path.endsWith('/admin_set_mfa_required')) {
            required = jsonDecode(request.body)['p_required'] as bool;
            body = null;
          } else if (path.endsWith('/challenge')) {
            body = {'id': 'challenge', 'expires_at': 2000000000};
          }
          return http.Response(
            jsonEncode(body),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    ))!;
    await tester.runAsync(
      () => client.auth.signInWithPassword(
        email: 'admin@example.test',
        password: 'synthetic',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AdminOperationsPage(
          client: client,
          canEdit: true,
          initialPage: 'security',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const Key('admin_mfa_required'));
    expect(tester.widget<SwitchListTile>(toggle).value, true);
    for (final expected in [false, true]) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Verify administrator'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '123456');
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, expected);
    }
    expect(calls.where((r) => r.url.path.endsWith('/verify')).length, 2);
    expect(calls.where((r) => r.method == 'DELETE'), isEmpty);
    expect(
      calls
          .where((r) => r.url.path.endsWith('/admin_set_mfa_required'))
          .map((r) => jsonDecode(r.body)['p_required']),
      [false, true],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
  });

  testWidgets('disabled preference skips the login challenge', (tester) async {
    final calls = <String>[];
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://example.test',
        'synthetic',
        httpClient: MockClient((request) async {
          calls.add(request.url.path);
          return http.Response(
            'false',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    ))!;
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await verifyAdminMfa(context, client);
            },
            child: const Text('Sign in'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(result, true);
    expect(calls, ['/rest/v1/rpc/admin_mfa_required']);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(client.dispose);
  });
}
