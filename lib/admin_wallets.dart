import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_design.dart';
import 'admin_destination.dart';
import 'support_page.dart';
import 'wallet_transfer.dart' show transferRequestId;

abstract class AdminWalletGateway {
  String get sessionKey;
  Future<List<Map<String, dynamic>>> search(String query, int offset);
  Future<Map<String, dynamic>> operate(Map<String, dynamic> params);
  Future<List<Map<String, dynamic>>> history(String user, int offset);
  Future<List<Map<String, dynamic>>> filteredSearch(
    String query,
    int offset,
    Map<String, dynamic> filters,
  );
  Future<List<Map<String, dynamic>>> filteredHistory(
    String user,
    int offset,
    Map<String, dynamic> filters,
  );
  Future<Map<String, dynamic>> insights();
}

class SupabaseAdminWalletGateway implements AdminWalletGateway {
  SupabaseAdminWalletGateway(
    this.client, {
    this.targetUserId,
    this.targetWalletNumber,
  }) : owner = client.auth.currentUser!.id;
  final SupabaseClient client;
  final String owner;
  final String? targetUserId, targetWalletNumber;
  @override
  String get sessionKey => 'admin_wallet_${client.rest.url}_$owner';
  void checkSession() {
    if (client.auth.currentUser?.id != owner) {
      throw StateError('Account changed.');
    }
  }

  List<Map<String, dynamic>> rows(dynamic value) => (value as List)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
  @override
  Future<List<Map<String, dynamic>>> search(String query, int offset) async {
    checkSession();
    if (targetUserId != null && query == targetWalletNumber) {
      if (offset > 0) return [];
      return rows(
        await client.rpc(
          'admin_wallet_for_user',
          params: {'p_user': targetUserId},
        ),
      );
    }
    return rows(
      await client.rpc(
        'admin_wallets',
        params: {'p_query': query, 'p_offset': offset, 'p_limit': 50},
      ),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> filteredSearch(
    String query,
    int offset,
    Map<String, dynamic> filters,
  ) async {
    checkSession();
    if (targetUserId != null &&
        query == targetWalletNumber &&
        filters.isEmpty) {
      return search(query, offset);
    }
    return rows(
      await client.rpc(
        'admin_wallets_filtered',
        params: {
          'p_query': query,
          'p_offset': offset,
          'p_limit': 50,
          'p_target_user': targetUserId != null && query == targetWalletNumber
              ? targetUserId
              : null,
          ...filters,
        },
      ),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> filteredHistory(
    String user,
    int offset,
    Map<String, dynamic> filters,
  ) async {
    checkSession();
    return rows(
      await client.rpc(
        'admin_wallet_history_filtered',
        params: {'p_user': user, 'p_offset': offset, ...filters},
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> insights() async {
    checkSession();
    return Map<String, dynamic>.from(
      await client.rpc('admin_wallet_insights') as Map,
    );
  }

  @override
  Future<Map<String, dynamic>> operate(Map<String, dynamic> params) async {
    checkSession();
    return Map<String, dynamic>.from(
      await client.rpc('admin_wallet_operate', params: params) as Map,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> history(String user, int offset) async {
    checkSession();
    return rows(
      await client.rpc(
        'admin_wallet_history',
        params: {'p_user': user, 'p_offset': offset},
      ),
    );
  }
}

String _t(BuildContext c, String en, String ml) => supportText(c, en, ml);
const _actions = {
  'add': 'Add coins',
  'deduct': 'Deduct',
  'debit': 'Debit',
  'hold': 'Hold',
  'release': 'Release hold',
  'transfer': 'Transfer',
  'activate': 'Activate',
  'deactivate': 'Deactivate',
};

class AdminWalletsPage extends StatefulWidget {
  const AdminWalletsPage({
    super.key,
    required this.gateway,
    required this.canEdit,
    this.initialQuery = '',
  });
  final AdminWalletGateway gateway;
  final bool canEdit;
  final String initialQuery;
  @override
  State<AdminWalletsPage> createState() => _AdminWalletsPageState();
}

class _AdminWalletsPageState extends State<AdminWalletsPage> {
  final search = TextEditingController();
  String query = '';
  int offset = 0;
  Map<String, dynamic> filters = {};
  late Future<Map<String, dynamic>> insightData;
  late Future<List<Map<String, dynamic>>> data;
  Map<String, dynamic>? pending;
  bool restoring = true, storageFailed = false;
  @override
  void initState() {
    super.initState();
    query = widget.initialQuery;
    search.text = query;
    load();
    insightData = widget.gateway.insights();
    restore();
  }

  Future<void> restore() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(
        widget.gateway.sessionKey,
      );
      if (!mounted) return;
      setState(() {
        pending = saved == null
            ? null
            : Map<String, dynamic>.from(jsonDecode(saved) as Map);
        restoring = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          restoring = false;
          storageFailed = true;
        });
      }
    }
  }

  void load() {
    data = widget.gateway.filteredSearch(query, offset, filters);
  }

  void refresh() => setState(() {
    load();
    insightData = widget.gateway.insights();
  });
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> operate(
    Map<String, dynamic> wallet,
    String action, {
    bool resume = false,
  }) async {
    if (!widget.canEdit ||
        restoring ||
        storageFailed ||
        (!resume && pending != null)) {
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WalletOperationDialog(
        gateway: widget.gateway,
        wallet: wallet,
        action: action,
        saved: resume ? pending : null,
        onPending: (value) {
          if (mounted) setState(() => pending = value);
        },
      ),
    );
    if (mounted) refresh();
  }

  Future<void> history(Map<String, dynamic> wallet) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _WalletHistory(gateway: widget.gateway, wallet: wallet),
    );
  }

  Future<void> editFilters() async {
    final min = TextEditingController(
      text: '${filters['p_min_balance'] ?? ''}',
    );
    final max = TextEditingController(
      text: '${filters['p_max_balance'] ?? ''}',
    );
    var status = filters['p_status'] as String? ?? 'all';
    var held = filters['p_held_only'] as bool? ?? false;
    String? error;
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Wallet filters'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text('All wallets'),
                      ),
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(
                        value: 'inactive',
                        child: Text('Inactive'),
                      ),
                    ],
                    onChanged: (v) => update(() => status = v!),
                  ),
                  TextField(
                    controller: min,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Minimum total balance',
                    ),
                  ),
                  TextField(
                    controller: max,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Maximum total balance',
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Only wallets with held coins'),
                    value: held,
                    onChanged: (v) => update(() => held = v ?? false),
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, <String, dynamic>{}),
              child: const Text('Clear filters'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final low = min.text.trim().isEmpty
                    ? null
                    : int.tryParse(min.text.trim());
                final high = max.text.trim().isEmpty
                    ? null
                    : int.tryParse(max.text.trim());
                if ((min.text.trim().isNotEmpty &&
                        (low == null || low < 0 || low > 2147483647)) ||
                    (max.text.trim().isNotEmpty &&
                        (high == null || high < 0 || high > 2147483647)) ||
                    (low != null && high != null && low > high)) {
                  update(() => error = 'Enter a valid balance range.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'p_status': status,
                  'p_min_balance': low,
                  'p_max_balance': high,
                  'p_held_only': held,
                });
              },
              child: const Text('Apply filters'),
            ),
          ],
        ),
      ),
    );
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    min.dispose();
    max.dispose();
    if (result != null && mounted) {
      setState(() {
        filters = result;
        offset = 0;
        load();
      });
    }
  }

  void submitSearch() => setState(() {
    query = search.text.trim();
    offset = 0;
    load();
  });

  @override
  Widget build(BuildContext context) => AdminDestinationScaffold(
    minBodyHeight: 330,
    destination: AdminDestination.adjustments,
    appBar: AdminPageBar(
      title: 'Wallets Management',
      icon: Icons.account_balance_wallet_outlined,
      desktop: adminWideHeader(context),
      subtitle: _t(
        context,
        'Find a wallet and manage coins, holds and access.',
        'Wallet കണ്ടെത്തി coins, hold, access എന്നിവ നിയന്ത്രിക്കുക.',
      ),
      actions: [
        IconButton(
          onPressed: refresh,
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: data,
      builder: (context, snapshot) {
        final rows =
            snapshot.connectionState == ConnectionState.done &&
                !snapshot.hasError
            ? snapshot.data ?? <Map<String, dynamic>>[]
            : null;
        return ListView(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width >= 700 ? 28 : 16,
            vertical: 24,
          ),
          children: [
            _WalletSearchPanel(
              controller: search,
              onSearch: submitSearch,
              onFilter: editFilters,
              filtersActive:
                  (filters['p_status'] ?? 'all') != 'all' ||
                  filters['p_min_balance'] != null ||
                  filters['p_max_balance'] != null ||
                  filters['p_held_only'] == true,
            ),
            if (!widget.canEdit) ...[
              const SizedBox(height: 16),
              const _WalletNotice(
                icon: Icons.visibility_outlined,
                title: 'Read-only access',
                message: 'You can search wallets and view their history.',
              ),
            ],
            if (storageFailed) ...[
              const SizedBox(height: 16),
              const _WalletNotice(
                icon: Icons.error_outline,
                title: 'Unable to restore pending operations',
                message: 'Reopen this page before making changes.',
                warning: true,
              ),
            ],
            if (pending != null) ...[
              const SizedBox(height: 16),
              _WalletNotice(
                icon: Icons.pending_actions_outlined,
                title: 'Wallet operation not confirmed',
                message: 'Check the saved request before starting another operation.',
                warning: true,
                action: FilledButton(
                  onPressed: widget.canEdit
                      ? () => operate(
                          Map<String, dynamic>.from(pending!['wallet'] as Map),
                          pending!['params']['p_action'] as String,
                          resume: true,
                        )
                      : null,
                  child: const Text('Resume request'),
                ),
              ),
            ],
            const SizedBox(height: 28),
            FutureBuilder<Map<String, dynamic>>(
              future: insightData,
              builder: (context, insight) {
                if (insight.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (insight.hasError || !insight.hasData) {
                  return _WalletNotice(
                    icon: Icons.cloud_off_outlined,
                    title: 'Unable to load wallet insights',
                    message: 'Check your connection and refresh.',
                    action: TextButton(
                      onPressed: refresh,
                      child: const Text('Retry insights'),
                    ),
                  );
                }
                return _WalletInsights(
                  data: insight.data!,
                  onFindWallet: (number) {
                    search.text = number;
                    submitSearch();
                  },
                );
              },
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Wallet directory',
                        style: TextStyle(
                          color: adminText,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Review balances and manage individual wallets',
                        style: TextStyle(color: _walletMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                if (rows != null)
                  _WalletPill(
                    label: '${rows.length} on this page',
                    color: adminAccent,
                  ),
              ],
            ),
            if (rows != null && rows.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => exportWalletCsv(
                    context,
                    'wallets-page.csv',
                    walletRowsCsv(rows),
                  ),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Export this page CSV'),
                ),
              ),
            const SizedBox(height: 16),
            if (snapshot.connectionState != ConnectionState.done)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (snapshot.hasError)
              _WalletEmpty(
                icon: Icons.cloud_off_outlined,
                title: 'Unable to load wallets',
                message: 'Please try again.',
                action: TextButton(
                  onPressed: refresh,
                  child: const Text('Retry'),
                ),
              )
            else if (rows!.isEmpty)
              const _WalletEmpty(
                icon: Icons.search_off_outlined,
                title: 'No wallets found',
                message: 'Try another name, user ID or wallet number.',
              )
            else
              for (final row in rows) ...[
                _WalletCard(
                  wallet: row,
                  canEdit: widget.canEdit,
                  actionsEnabled:
                      !restoring && !storageFailed && pending == null,
                  onHistory: () => history(row),
                  onAction: (action) => operate(row, action),
                ),
                const SizedBox(height: 16),
              ],
            if (rows != null)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: offset == 0
                        ? null
                        : () => setState(() {
                            offset -= 50;
                            load();
                          }),
                    child: const Text('Previous'),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'Page ${offset ~/ 50 + 1}',
                      style: const TextStyle(
                        color: _walletMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: rows.length < 50
                        ? null
                        : () => setState(() {
                            offset += 50;
                            load();
                          }),
                    child: const Text('Next'),
                  ),
                ],
              ),
          ],
        );
      },
    ),
  );
}

const _walletMuted = Color(0xff716b85);
const _walletBorder = Color(0xffe9e5f1);

BoxDecoration _walletSurface() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(color: _walletBorder),
  boxShadow: [
    BoxShadow(
      color: const Color(0xff27134f).withValues(alpha: .035),
      blurRadius: 20,
      offset: const Offset(0, 6),
    ),
  ],
);

class _WalletSearchPanel extends StatelessWidget {
  const _WalletSearchPanel({
    required this.controller,
    required this.onSearch,
    required this.onFilter,
    required this.filtersActive,
  });
  final TextEditingController controller;
  final VoidCallback onSearch, onFilter;
  final bool filtersActive;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: _walletSurface(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'FIND A WALLET',
          style: TextStyle(
            color: adminAccent,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Search the directory',
          style: TextStyle(
            color: adminText,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                maxLength: 100,
                onSubmitted: (_) => onSearch(),
                decoration: InputDecoration(
                  hintText: _t(
                    context,
                    'Search name, user ID or wallet number',
                    'പേര്, User ID, wallet നമ്പർ തിരയുക',
                  ),
                  prefixIcon: const Icon(Icons.search, color: _walletMuted),
                  counterText: '',
                  filled: true,
                  fillColor: const Color(0xfff7f6fa),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: onSearch,
              style: FilledButton.styleFrom(
                backgroundColor: adminAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 19,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onFilter,
            icon: const Icon(Icons.tune),
            label: Text(
              filtersActive ? 'Advanced filters · active' : 'Advanced filters',
            ),
          ),
        ),
      ],
    ),
  );
}

class _WalletInsights extends StatelessWidget {
  const _WalletInsights({required this.data, required this.onFindWallet});
  final Map<String, dynamic> data;
  final ValueChanged<String> onFindWallet;
  @override
  Widget build(BuildContext context) {
    final large = (data['large_entries'] as List?) ?? [];
    final holds = (data['long_holds'] as List?) ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'ALL WALLETS',
          style: TextStyle(
            color: adminAccent,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900
                ? 4
                : constraints.maxWidth >= 500
                ? 2
                : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final item in [
                  (
                    'Wallets',
                    data['wallet_count'],
                    Icons.account_balance_wallet_outlined,
                    adminAccent,
                  ),
                  (
                    'Total coins',
                    data['total'],
                    Icons.toll_outlined,
                    const Color(0xff7550c8),
                  ),
                  (
                    'Available coins',
                    data['available'],
                    Icons.check_circle_outline,
                    const Color(0xff16886f),
                  ),
                  (
                    'Held coins',
                    data['held'],
                    Icons.lock_outline,
                    const Color(0xffb8752c),
                  ),
                ])
                  SizedBox(
                    width: width,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: _walletSurface(),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: item.$4.withValues(alpha: .09),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(item.$3, color: item.$4),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.$1,
                                  style: const TextStyle(
                                    color: _walletMuted,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  '${item.$2}',
                                  style: const TextStyle(
                                    color: adminText,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        Container(
          decoration: _walletSurface(),
          child: Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              leading: const Icon(
                Icons.notifications_active_outlined,
                color: Color(0xffb8752c),
              ),
              title: const Text(
                'Wallet alerts',
                style: TextStyle(color: adminText, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${large.length} large entries · ${holds.length} long-held balances (up to 10 each)',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              children: [
                const Text(
                  'Signals for review: ledger entries of 1,000 coins or more in the last 24 hours, and wallets with a continuously held balance for over 7 days. Partial releases may change which coins are held.',
                  style: TextStyle(color: _walletMuted, fontSize: 12),
                ),
                if (large.isEmpty && holds.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No wallet alerts'),
                  ),
                for (final raw in large)
                  Builder(
                    builder: (context) {
                      final row = Map<String, dynamic>.from(raw as Map);
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.trending_up),
                        title: Text(
                          '${row['display_name']} · ${row['amount']} coins',
                        ),
                        subtitle: Text(
                          'Ledger: ${row['reason']} · ${row['created_at']} · Ref: ${row['reference'] ?? '—'}',
                        ),
                        trailing: TextButton(
                          onPressed: () =>
                              onFindWallet('${row['wallet_number']}'),
                          child: const Text('Find wallet'),
                        ),
                      );
                    },
                  ),
                for (final raw in holds)
                  Builder(
                    builder: (context) {
                      final row = Map<String, dynamic>.from(raw as Map);
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.lock_clock_outlined),
                        title: Text(
                          '${row['display_name']} · ${row['held_balance']} held',
                        ),
                        subtitle: Text(
                          'Held continuously since ${row['held_since']}',
                        ),
                        trailing: TextButton(
                          onPressed: () =>
                              onFindWallet('${row['wallet_number']}'),
                          child: const Text('Find wallet'),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String _csvCell(Object? raw) {
  var value = raw?.toString() ?? '';
  if (RegExp(r'^[\s]*[=+@-]').hasMatch(value)) value = "'$value";
  return '"${value.replaceAll('"', '""')}"';
}

String walletRowsCsv(List<Map<String, dynamic>> rows) => [
  'Name,User ID,Wallet number,Total,Available,Held,Status',
  for (final row in rows)
    [
      row['display_name'],
      row['public_id'],
      row['wallet_number'],
      row['balance'],
      row['available_balance'],
      row['held_balance'],
      row['is_active'] == true ? 'Active' : 'Inactive',
    ].map(_csvCell).join(','),
].join('\r\n');

String walletHistoryCsv(List<Map<String, dynamic>> rows) => [
  'Date UTC,Action,Coins,Reason,Administrator,Reference',
  for (final row in rows)
    [
      row['created_at'],
      row['action'],
      row['amount'],
      row['reason'],
      row['actor'],
      (row['result'] as Map?)?['reference'] ?? row['id'],
    ].map(_csvCell).join(','),
].join('\r\n');

Future<void> exportWalletCsv(
  BuildContext context,
  String name,
  String csv,
) async {
  try {
    final location = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: [
        const XTypeGroup(label: 'CSV', extensions: ['csv']),
      ],
    );
    if (location == null) return;
    await XFile.fromData(
      Uint8List.fromList(utf8.encode(csv)),
      mimeType: 'text/csv',
      name: name,
    ).saveTo(location.path);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('CSV exported.')));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Unable to export CSV.')));
    }
  }
}

class _WalletCard extends StatelessWidget {
  const _WalletCard({
    required this.wallet,
    required this.canEdit,
    required this.actionsEnabled,
    required this.onHistory,
    required this.onAction,
  });
  final Map<String, dynamic> wallet;
  final bool canEdit, actionsEnabled;
  final VoidCallback onHistory;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final active = wallet['is_active'] == true;
    final name = '${wallet['display_name'] ?? 'Unknown'}';
    final initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _walletSurface(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xffeee7ff), Color(0xffe3d6ff)],
                  ),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: adminAccent,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: adminText,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    SelectableText(
                      'User ID: ${wallet['public_id']}  ·  Wallet number: ${wallet['wallet_number']}',
                      style: const TextStyle(color: _walletMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _WalletPill(
                label: active ? 'Active' : 'Inactive',
                color: active
                    ? const Color(0xff16886f)
                    : const Color(0xffb8752c),
              ),
            ],
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 560 ? 3 : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 10) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final balance in [
                    ('Total', wallet['balance'], Icons.toll_outlined),
                    (
                      'Available',
                      wallet['available_balance'],
                      Icons.account_balance_wallet_outlined,
                    ),
                    ('Held', wallet['held_balance'], Icons.lock_outline),
                  ])
                    SizedBox(
                      width: width,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xfff8f7fb),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(balance.$3, size: 19, color: adminAccent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '${balance.$1}: ${balance.$2} ${balance.$1 == 'Total' ? 'coins' : ''}'
                                    .trim(),
                                style: const TextStyle(
                                  color: adminText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: _walletBorder),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: onHistory,
                icon: const Icon(Icons.history, size: 18),
                label: const Text('Operation history'),
              ),
              if (canEdit)
                for (final action in _actions.entries)
                  if (action.key != (active ? 'activate' : 'deactivate'))
                    OutlinedButton(
                      onPressed: actionsEnabled
                          ? () => onAction(action.key)
                          : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: action.key == 'deactivate'
                            ? const Color(0xffa55054)
                            : adminAccent,
                        side: BorderSide(
                          color: action.key == 'deactivate'
                              ? const Color(0xffefdadd)
                              : const Color(0xffded3f5),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(action.value),
                    ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WalletPill extends StatelessWidget {
  const _WalletPill({required this.label, required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}

class _WalletNotice extends StatelessWidget {
  const _WalletNotice({
    required this.icon,
    required this.title,
    required this.message,
    this.warning = false,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final bool warning;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: _walletSurface(),
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(icon, color: warning ? const Color(0xffb8752c) : adminAccent),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: adminText,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              message,
              style: const TextStyle(color: _walletMuted, fontSize: 12),
            ),
          ],
        ),
        ?action,
      ],
    ),
  );
}

class _WalletEmpty extends StatelessWidget {
  const _WalletEmpty({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title, message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(32),
    decoration: _walletSurface(),
    child: Column(
      children: [
        Icon(icon, size: 32, color: adminAccent),
        const SizedBox(height: 12),
        Text(
          title,
          style: const TextStyle(
            color: adminText,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _walletMuted),
        ),
        ?action,
      ],
    ),
  );
}

class _WalletOperationDialog extends StatefulWidget {
  const _WalletOperationDialog({
    required this.gateway,
    required this.wallet,
    required this.action,
    required this.saved,
    required this.onPending,
  });
  final AdminWalletGateway gateway;
  final Map<String, dynamic> wallet;
  final String action;
  final Map<String, dynamic>? saved;
  final ValueChanged<Map<String, dynamic>?> onPending;
  @override
  State<_WalletOperationDialog> createState() => _WalletOperationDialogState();
}

class _WalletOperationDialogState extends State<_WalletOperationDialog> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(),
      reason = TextEditingController(),
      recipientWallet = TextEditingController();
  Map<String, dynamic>? pending, recipient;
  bool busy = false, reviewing = false;
  String? error;
  bool get stateOnly =>
      widget.action == 'activate' || widget.action == 'deactivate';
  @override
  void initState() {
    super.initState();
    pending = widget.saved;
    if (pending != null) {
      final params = pending!['params'] as Map;
      amount.text = '${params['p_amount']}';
      reason.text = params['p_reason'] as String;
      recipientWallet.text = params['p_recipient_wallet'] as String? ?? '';
      recipient = pending!['recipient'] == null
          ? null
          : Map<String, dynamic>.from(pending!['recipient'] as Map);
    }
  }

  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    recipientWallet.dispose();
    super.dispose();
  }

  Future<void> lookup() async {
    final number = recipientWallet.text.trim();
    if (!RegExp(r'^[1-9][0-9]{9}$').hasMatch(number)) {
      setState(() => error = 'Enter a 10-digit wallet number.');
      return;
    }
    setState(() {
      busy = true;
      recipient = null;
      error = null;
    });
    try {
      final rows = await widget.gateway.search(number, 0);
      if (!mounted) return;
      final exact = rows.where(
        (r) =>
            r['wallet_number'] == number &&
            r['user_id'] != widget.wallet['user_id'],
      );
      setState(() {
        recipient = exact.isEmpty ? null : exact.first;
        if (recipient == null) error = 'Choose another valid recipient wallet.';
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Unable to check recipient. Retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || (pending == null && !form.currentState!.validate())) return;
    if (widget.action == 'transfer' && recipient == null) {
      setState(() => error = 'Check the recipient wallet first.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    var saved = pending != null;
    try {
      final command =
          pending ??
          {
            'wallet': widget.wallet,
            'recipient': recipient,
            'params': {
              'p_request': transferRequestId(),
              'p_user': widget.wallet['user_id'],
              'p_action': widget.action,
              'p_amount': stateOnly ? 0 : int.parse(amount.text.trim()),
              'p_reason': reason.text.trim(),
              'p_recipient_wallet': widget.action == 'transfer'
                  ? recipient!['wallet_number']
                  : null,
              'p_recipient': widget.action == 'transfer'
                  ? recipient!['user_id']
                  : null,
            },
          };
      final params = Map<String, dynamic>.from(command['params'] as Map);
      setState(() => reviewing = true);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Review wallet operation'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_actions[params['p_action']]} · ${widget.wallet['display_name']}',
                ),
                Text('Wallet: ${widget.wallet['wallet_number']}'),
                Text(
                  'Last loaded balance: ${widget.wallet['balance']} total · ${widget.wallet['available_balance']} available · ${widget.wallet['held_balance']} held',
                ),
                if (!stateOnly) Text('Amount: ${params['p_amount']} coins'),
                if (params['p_recipient_wallet'] != null)
                  Text(
                    'Recipient: ${recipient?['display_name']} · ${params['p_recipient_wallet']}',
                  ),
                Text('Reason: ${params['p_reason']}'),
                const SizedBox(height: 12),
                const Text(
                  'The server checks the current balance when this is applied.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm operation'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => reviewing = false);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(
        widget.gateway.sessionKey,
        jsonEncode(command),
      )) {
        throw StateError('Cannot save request');
      }
      saved = true;
      pending = command;
      widget.onPending(command);
      final result = await widget.gateway
          .operate(Map<String, dynamic>.from(command['params'] as Map))
          .timeout(const Duration(seconds: 25));
      if (result['id'] is! String ||
          result['balance'] is! int ||
          result['held_balance'] is! int) {
        throw StateError('Invalid receipt');
      }
      if (!await prefs.remove(widget.gateway.sessionKey)) {
        throw StateError('Cannot clear request');
      }
      pending = null;
      widget.onPending(null);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Wallet operation completed${result['reference'] == null ? '' : ' · ${result['reference']}'}',
          ),
        ),
      );
      Navigator.pop(context);
    } on PostgrestException catch (e) {
      // A business exception rolls the entire SQL transaction back. Other errors
      // may have lost the response after commit: retain the exact saved request.
      if (e.code == 'P0001' &&
          const {
            'Invalid wallet operation.',
            'Enter valid operation details.',
            'Choose another valid recipient wallet.',
            'Wallet unavailable.',
            'Recipient wallet unavailable.',
            'Not enough available coins.',
            'Amount exceeds held coins.',
            'Wallet balance limit exceeded.',
            'Wallet is inactive. Activate it before spending.',
          }.contains(e.message)) {
        try {
          if (await (await SharedPreferences.getInstance()).remove(
            widget.gateway.sessionKey,
          )) {
            pending = null;
            widget.onPending(null);
          }
        } catch (_) {
          /* Retry the saved request if cleanup failed. */
        }
      }
      if (mounted) {
        setState(
          () => error = e.code == 'P0001'
              ? e.message
              : 'Unable to complete operation. Check your access and retry.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = saved
              ? 'Operation not confirmed. Retry the same saved request.'
              : 'Unable to save request. Try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          reviewing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(_actions[widget.action]!),
      content: SizedBox(
        width: 480,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.wallet['display_name']} · User ID: ${widget.wallet['public_id']}',
                ),
                SelectableText('Wallet: ${widget.wallet['wallet_number']}'),
                const SizedBox(height: 12),
                Text(switch (widget.action) {
                  'hold' => 'Reserve coins without changing the total balance. Held coins cannot be spent.',
                  'release' => 'Make held coins available to spend again.',
                  'deactivate' => 'Stop outgoing spending. Incoming credits and bonuses will still be recorded.',
                  'deduct' || 'debit' => 'Remove the entered coins from the available balance immediately.',
                  _ => 'This operation takes effect immediately.',
                }),
                if (!stateOnly)
                  TextFormField(
                    controller: amount,
                    enabled: pending == null && !busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Coins'),
                    validator: (v) {
                      final n = int.tryParse(v?.trim() ?? '');
                      return n == null || n <= 0 || n > 2147483647
                          ? 'Enter a positive whole coin amount.'
                          : null;
                    },
                  ),
                if (widget.action == 'transfer') ...[
                  TextFormField(
                    controller: recipientWallet,
                    enabled: pending == null && !busy,
                    maxLength: 10,
                    decoration: const InputDecoration(
                      labelText: 'Recipient wallet number',
                    ),
                    onChanged: (_) => setState(() => recipient = null),
                  ),
                  OutlinedButton(
                    onPressed: busy || pending != null ? null : lookup,
                    child: const Text('Check recipient'),
                  ),
                  if (recipient != null)
                    Text(
                      'To: ${recipient!['display_name']} · User ID: ${recipient!['public_id']} · Wallet: ${recipient!['wallet_number']}',
                    ),
                ],
                TextFormField(
                  controller: reason,
                  enabled: pending == null && !busy,
                  maxLength: 1000,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true) ? 'Enter a reason.' : null,
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (busy && !reviewing) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(pending == null ? 'Cancel' : 'Close; keep saved request'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(pending == null ? 'Apply now' : 'Retry saved request'),
        ),
      ],
    ),
  );
}

class _WalletHistory extends StatefulWidget {
  const _WalletHistory({required this.gateway, required this.wallet});
  final AdminWalletGateway gateway;
  final Map<String, dynamic> wallet;
  @override
  State<_WalletHistory> createState() => _WalletHistoryState();
}

class _WalletHistoryState extends State<_WalletHistory> {
  int offset = 0;
  Map<String, dynamic> filters = {};
  late Future<List<Map<String, dynamic>>> data = widget.gateway.filteredHistory(
    widget.wallet['user_id'] as String,
    offset,
    filters,
  );
  void page(int value) => setState(() {
    offset = value;
    data = widget.gateway.filteredHistory(
      widget.wallet['user_id'] as String,
      offset,
      filters,
    );
  });

  Future<void> editHistoryFilters() async {
    final actor = TextEditingController(
      text: filters['p_actor'] as String? ?? '',
    );
    final reference = TextEditingController(
      text: filters['p_reference'] as String? ?? '',
    );
    final from = TextEditingController(
      text: filters['p_from'] as String? ?? '',
    );
    final to = TextEditingController(text: filters['p_to'] as String? ?? '');
    var action = filters['p_action'] as String? ?? '';
    String? error;
    DateTime? parseDate(String input) {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(input)) return null;
      final date = DateTime.tryParse(input);
      return date != null &&
              date.year >= 1 &&
              date.toIso8601String().substring(0, 10) == input
          ? date
          : null;
    }

    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Filter operation history'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: action,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Operation type',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All operations'),
                      ),
                      for (final entry in _actions.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            entry.value,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      const DropdownMenuItem(
                        value: 'transfer_received',
                        child: Text(
                          'Transfer received',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (v) => update(() => action = v!),
                  ),
                  TextField(
                    controller: actor,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Administrator email',
                      counterText: '',
                    ),
                  ),
                  TextField(
                    controller: reference,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Reference',
                      counterText: '',
                    ),
                  ),
                  TextField(
                    controller: from,
                    decoration: const InputDecoration(
                      labelText: 'From date UTC (YYYY-MM-DD)',
                    ),
                  ),
                  TextField(
                    controller: to,
                    decoration: const InputDecoration(
                      labelText: 'To date UTC (YYYY-MM-DD)',
                    ),
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, <String, dynamic>{}),
              child: const Text('Clear filters'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final start = from.text.trim();
                final end = to.text.trim();
                final startDate = start.isEmpty ? null : parseDate(start);
                final endDate = end.isEmpty ? null : parseDate(end);
                if ((start.isNotEmpty && startDate == null) ||
                    (end.isNotEmpty && endDate == null) ||
                    (startDate != null &&
                        endDate != null &&
                        startDate.isAfter(endDate))) {
                  update(() => error = 'Enter valid dates in order.');
                  return;
                }
                Navigator.pop(dialogContext, {
                  'p_action': action,
                  'p_actor': actor.text.trim(),
                  'p_reference': reference.text.trim(),
                  'p_from': start.isEmpty ? null : start,
                  'p_to': end.isEmpty ? null : end,
                });
              },
              child: const Text('Apply filters'),
            ),
          ],
        ),
      ),
    );
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    actor.dispose();
    reference.dispose();
    from.dispose();
    to.dispose();
    if (result != null && mounted) {
      filters = result;
      page(0);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Wallet details · ${widget.wallet['display_name']}'),
    content: SizedBox(
      width: 700,
      height: 480,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            'User ID: ${widget.wallet['public_id']} · Wallet: ${widget.wallet['wallet_number']}',
          ),
          Text(
            'Total: ${widget.wallet['balance']} · Available: ${widget.wallet['available_balance']} · Held: ${widget.wallet['held_balance']} · ${widget.wallet['is_active'] == true ? 'Active' : 'Inactive'}',
          ),
          const SizedBox(height: 8),
          const Text(
            'Operation history',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const Text(
            'Administrator operations only',
            style: TextStyle(color: _walletMuted, fontSize: 12),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: data,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => page(offset),
                      child: const Text('Unable to load history. Retry'),
                    ),
                  );
                }
                final rows = snapshot.data!;
                return Column(
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: editHistoryFilters,
                          icon: const Icon(Icons.filter_list),
                          label: const Text('Filter history'),
                        ),
                        if (rows.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => exportWalletCsv(
                              context,
                              'wallet-history-page.csv',
                              walletHistoryCsv(rows),
                            ),
                            icon: const Icon(Icons.download_outlined),
                            label: const Text('Export this page CSV'),
                          ),
                      ],
                    ),
                    Expanded(
                      child: rows.isEmpty
                          ? const Center(child: Text('No wallet operations'))
                          : ListView(
                              children: [
                                for (final row in rows)
                                  ListTile(
                                    title: Text(
                                      '${row['action']} · ${row['amount']} coins',
                                    ),
                                    subtitle: Text(
                                      '${row['reason']}\n${row['actor']} · ${row['created_at']}\nReference: ${(row['result'] as Map?)?['reference'] ?? row['id']}',
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Previous',
                          onPressed: offset == 0
                              ? null
                              : () => page(offset - 50),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text('Page ${offset ~/ 50 + 1}'),
                        IconButton(
                          tooltip: 'Next',
                          onPressed: rows.length < 50
                              ? null
                              : () => page(offset + 50),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
