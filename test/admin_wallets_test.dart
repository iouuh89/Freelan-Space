import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:growth_circle/admin_wallets.dart';

final alice = <String, dynamic>{
  'user_id': 'alice',
  'public_id': '12345678',
  'display_name': 'Alice',
  'wallet_number': '1234567890',
  'balance': 100,
  'held_balance': 20,
  'available_balance': 80,
  'is_active': true,
};
final bob = <String, dynamic>{
  ...alice,
  'user_id': 'bob',
  'public_id': '87654321',
  'display_name': 'Bob',
  'wallet_number': '2345678901',
};

class Wallets implements AdminWalletGateway {
  @override
  String get sessionKey => 'wallet-test-owner-project';
  final searches = <(String, int)>[];
  final commands = <Map<String, dynamic>>[];
  Object? failure;
  @override
  Future<List<Map<String, dynamic>>> search(String query, int offset) async {
    searches.add((query, offset));
    if (query == bob['wallet_number'] || query == 'Bob') return [bob];
    return [alice];
  }

  final searchFilters = <Map<String, dynamic>>[];
  final historyFilters = <Map<String, dynamic>>[];
  @override
  Future<List<Map<String, dynamic>>> filteredSearch(
    String query,
    int offset,
    Map<String, dynamic> filters,
  ) {
    searchFilters.add(Map.from(filters));
    return search(query, offset);
  }

  @override
  Future<List<Map<String, dynamic>>> filteredHistory(
    String user,
    int offset,
    Map<String, dynamic> filters,
  ) async {
    historyFilters.add(Map.from(filters));
    return [];
  }

  @override
  Future<Map<String, dynamic>> insights() async => {
    'wallet_count': 2,
    'total': 200,
    'available': 160,
    'held': 40,
    'large_entries': [],
    'long_holds': [],
  };
  @override
  Future<Map<String, dynamic>> operate(Map<String, dynamic> params) async {
    commands.add(Map.from(params));
    if (failure != null) throw failure!;
    return {
      'id': 'receipt',
      'balance': 105,
      'held_balance': 20,
      'reference': '100000000001',
    };
  }

  @override
  Future<List<Map<String, dynamic>>> history(String user, int offset) async =>
      [];
}

Future<void> show(
  WidgetTester tester,
  Wallets gateway, {
  bool edit = true,
  bool narrow = false,
}) async {
  if (!narrow) {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  await tester.pumpWidget(
    MaterialApp(
      home: AdminWalletsPage(gateway: gateway, canEdit: edit),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, {String coins = '5'}) async {
  await tester.enterText(find.widgetWithText(TextFormField, 'Coins'), coins);
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Reason'),
    'Synthetic correction',
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'wallet search shows name, public ID, wallet number, available and held balance',
    (tester) async {
      final gateway = Wallets();
      await show(tester, gateway);
      expect(find.text('Wallets Management'), findsOneWidget);
      expect(find.textContaining('12345678'), findsOneWidget);
      expect(find.textContaining('1234567890'), findsOneWidget);
      expect(find.textContaining('Available: 80'), findsOneWidget);
      for (final label in [
        'Add coins',
        'Deduct',
        'Debit',
        'Hold',
        'Release hold',
        'Transfer',
        'Deactivate',
      ]) {
        expect(find.widgetWithText(OutlinedButton, label), findsOneWidget);
      }
      expect(find.textContaining('Approve'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Bob');
      await tester.tap(find.widgetWithText(FilledButton, 'Search'));
      await tester.pumpAndSettle();
      expect(gateway.searches.last, ('Bob', 0));
      expect(
        find.text('Bob', findRichText: false, skipOffstage: true).hitTestable(),
        findsWidgets,
      );
      expect(find.textContaining('87654321'), findsOneWidget);
    },
  );
  testWidgets(
    'single editor can add coins directly; invalid amounts never reach server',
    (tester) async {
      final gateway = Wallets();
      await show(tester, gateway);
      await tester.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Add coins'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Add coins'));
      await tester.pumpAndSettle();
      await fill(tester, coins: '-1');
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      expect(gateway.commands, isEmpty);
      await fill(tester);
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      expect(gateway.commands, isEmpty);
      expect(find.textContaining('Last loaded balance:'), findsOneWidget);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(gateway.commands, isEmpty);
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm operation'));
      await tester.pumpAndSettle();
      expect(gateway.commands.single['p_action'], 'add');
      expect(gateway.commands.single['p_amount'], 5);
      expect(gateway.commands.single['p_user'], 'alice');
      expect(find.textContaining('Wallet operation completed'), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).containsKey(gateway.sessionKey),
        false,
      );
    },
  );
  testWidgets(
    'unknown result survives page restart and retries the identical request',
    (tester) async {
      final gateway = Wallets()..failure = TimeoutException('lost response');
      await show(tester, gateway);
      await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Debit'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Debit'));
      await tester.pumpAndSettle();
      await fill(tester);
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm operation'));
      await tester.pumpAndSettle();
      final first = gateway.commands.single;
      final prefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(prefs.getString(gateway.sessionKey)!) as Map)['params'],
        first,
      );
      await tester.tap(find.text('Close; keep saved request'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await show(tester, gateway);
      await tester.scrollUntilVisible(
        find.widgetWithText(OutlinedButton, 'Add coins'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Add coins'),
            )
            .onPressed,
        isNull,
      );
      gateway.failure = null;
      await tester.ensureVisible(find.text('Resume request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume request'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.widgetWithText(TextFormField, 'Coins'))
            .enabled,
        false,
      );
      await tester.tap(find.text('Retry saved request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm operation'));
      await tester.pumpAndSettle();
      expect(gateway.commands, [first, first]);
      expect(prefs.containsKey(gateway.sessionKey), false);
    },
  );
  testWidgets(
    'transfer requires a verified recipient identity before submitting',
    (tester) async {
      final gateway = Wallets();
      await show(tester, gateway);
      await tester.ensureVisible(
        find.widgetWithText(OutlinedButton, 'Transfer'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Transfer'));
      await tester.pumpAndSettle();
      await fill(tester);
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      expect(gateway.commands, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Recipient wallet number'),
        bob['wallet_number'] as String,
      );
      await tester.tap(find.text('Check recipient'));
      await tester.pumpAndSettle();
      expect(find.textContaining('To: Bob'), findsOneWidget);
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm operation'));
      await tester.pumpAndSettle();
      expect(gateway.commands.single['p_recipient'], 'bob');
      expect(
        gateway.commands.single['p_recipient_wallet'],
        bob['wallet_number'],
      );
    },
  );
  testWidgets(
    'viewer can search and inspect history but has no wallet mutation buttons',
    (tester) async {
      await show(tester, Wallets(), edit: false);
      expect(find.text('Read-only access'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
      await tester.ensureVisible(find.text('Operation history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Operation history'));
      await tester.pumpAndSettle();
      expect(find.text('No wallet operations'), findsOneWidget);
    },
  );
  testWidgets('wallet controls remain reachable in a narrow window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await show(tester, Wallets(), narrow: true);
    await tester.scrollUntilVisible(
      find.widgetWithText(OutlinedButton, 'Add coins'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(
      find.widgetWithText(OutlinedButton, 'Add coins'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Add coins'));
    await tester.pumpAndSettle();
    expect(find.text('Apply now'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Operation history'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.text('Operation history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Operation history'));
    await tester.pumpAndSettle();
    expect(find.text('No wallet operations'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'wallet details layout');
    await tester.tap(find.text('Filter history'));
    await tester.pumpAndSettle();
    expect(find.text('Filter operation history'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('filters and wallet details pass values to the gateway', (
    tester,
  ) async {
    final gateway = Wallets();
    await show(tester, gateway);
    expect(find.text('Total coins'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);
    await tester.tap(find.text('Advanced filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All wallets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inactive').last);
    await tester.enterText(
      find.widgetWithText(TextField, 'Minimum total balance'),
      '10',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Maximum total balance'),
      '100',
    );
    await tester.tap(find.text('Only wallets with held coins'));
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(gateway.searchFilters.last, {
      'p_status': 'inactive',
      'p_min_balance': 10,
      'p_max_balance': 100,
      'p_held_only': true,
    });
    await tester.ensureVisible(find.text('Operation history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Operation history'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wallet details'), findsOneWidget);
    await tester.tap(find.text('Filter history'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Administrator email'),
      'admin@example.test',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Reference'), 'ABC');
    await tester.enterText(
      find.widgetWithText(TextField, 'From date UTC (YYYY-MM-DD)'),
      '2026-12-01',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'To date UTC (YYYY-MM-DD)'),
      '2026-12-03',
    );
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(gateway.historyFilters.last, {
      'p_action': '',
      'p_actor': 'admin@example.test',
      'p_reference': 'ABC',
      'p_from': '2026-12-01',
      'p_to': '2026-12-03',
    });
  });

  test('wallet exports quote values and neutralize spreadsheet formulas', () {
    expect(
      walletRowsCsv([
        {...alice, 'display_name': '=SUM(1,2)'},
      ]),
      contains("\"'=SUM(1,2)\""),
    );
    expect(
      walletHistoryCsv([
        {
          'created_at': '2026-12-01',
          'action': 'add',
          'amount': 1,
          'reason': '"quoted"',
          'actor': '@admin',
          'id': 'abc',
        },
      ]),
      contains('""quoted""'),
    );
    expect(
      walletHistoryCsv([
        {'actor': '@admin'},
      ]),
      contains("\"'@admin\""),
    );
  });

  testWidgets(
    'server business rejection allows correction, access denial retains unknown request',
    (tester) async {
      final gateway = Wallets()
        ..failure = const PostgrestException(
          message: 'Not enough available coins.',
          code: 'P0001',
        );
      await show(tester, gateway);
      await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Hold'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Hold'));
      await tester.pumpAndSettle();
      await fill(tester);
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm operation'));
      await tester.pumpAndSettle();
      expect(find.text('Not enough available coins.'), findsOneWidget);
      expect(find.text('Apply now'), findsOneWidget);
      gateway.failure = const PostgrestException(
        message: 'Editor access required.',
        code: 'P0001',
      );
      await tester.tap(find.text('Apply now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm operation'));
      await tester.pumpAndSettle();
      expect(find.text('Retry saved request'), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).containsKey(gateway.sessionKey),
        true,
      );
    },
  );
}
