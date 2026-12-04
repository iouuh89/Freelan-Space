import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'user_localization.dart';

/// Support reference tickets put a reference on its own line in a user message.
final _referencePattern = RegExp(
  r'^[ \t]*Reference:[ \t]*((?:RG|RF)[0-9]{10}|[0-9]{12})[ \t]*\r?$',
  multiLine: true,
);
List<String> supportReferences(String text) => _referencePattern
    .allMatches(text)
    .map((match) => match.group(1)!)
    .toSet()
    .toList();

class AdminSupportMessageBody extends StatelessWidget {
  const AdminSupportMessageBody({
    super.key,
    required this.text,
    required this.style,
    required this.client,
    required this.ticket,
  });
  final String text, ticket;
  final TextStyle style;
  final SupabaseClient client;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    var cursor = 0;
    for (final match in _referencePattern.allMatches(text)) {
      var before = text.substring(cursor, match.start);
      if (before.endsWith('\n')) {
        before = before.substring(0, before.length - 1);
      }
      if (before.isNotEmpty) children.add(SelectableText(before, style: style));
      final reference = match.group(1)!;
      children.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: SelectableText(match.group(0)!, style: style)),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: () => showSupportReferenceDetails(
                context,
                client,
                ticket,
                reference,
              ),
              icon: const Icon(Icons.search, size: 18),
              label: Text(userText(context, 'Check', 'പരിശോധിക്കുക')),
            ),
          ],
        ),
      );
      cursor = match.end;
      if (cursor < text.length && text[cursor] == '\n') cursor++;
    }
    final remaining = text.substring(cursor);
    if (remaining.isNotEmpty) {
      children.add(SelectableText(remaining, style: style));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

Future<void> showSupportReferenceDetails(
  BuildContext context,
  SupabaseClient client,
  String ticket,
  String reference,
) => showDialog<void>(
  context: context,
  builder: (_) =>
      _ReferenceDialog(client: client, ticket: ticket, reference: reference),
);

class _ReferenceDialog extends StatefulWidget {
  const _ReferenceDialog({
    required this.client,
    required this.ticket,
    required this.reference,
  });
  final SupabaseClient client;
  final String ticket, reference;
  @override
  State<_ReferenceDialog> createState() => _ReferenceDialogState();
}

class _ReferenceDialogState extends State<_ReferenceDialog> {
  final scrollController = ScrollController();
  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  late Future<List<dynamic>> data = load();
  Future<List<dynamic>> load() async => await widget.client.rpc(
    'admin_support_reference_details',
    params: {'p_ticket': widget.ticket, 'p_reference': widget.reference},
  ) as List<dynamic>;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(userText(context, 'Reference details', 'Reference വിവരങ്ങൾ')),
    content: SizedBox(
      width: 600,
      child: FutureBuilder<List<dynamic>>(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  userText(
                    context,
                    'Unable to load reference details.',
                    'Reference വിവരങ്ങൾ ലഭിച്ചില്ല.',
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    data = load();
                  }),
                  child: Text(userText(context, 'Retry', 'വീണ്ടും ശ്രമിക്കുക')),
                ),
              ],
            );
          }
          if (!snapshot.hasData) {
            return const SizedBox(
              height: 100,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.data!.isEmpty) {
            return Text(
              userText(
                context,
                'No matching record is available for this chat.',
                'ഈ chat-ന് അനുയോജ്യമായ വിവരങ്ങൾ ലഭ്യമല്ല.',
              ),
            );
          }
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .65,
            ),
            child: Scrollbar(
              controller: scrollController,
              thumbVisibility: true,
              child: ListView(
                controller: scrollController,
                shrinkWrap: true,
                children: [
                  SelectableText(
                    '${userText(context, 'Reference', 'Reference')}: ${widget.reference}',
                  ),
                  const SizedBox(height: 12),
                  for (final row in snapshot.data!)
                    _ReferenceDetails(
                      row: Map<String, dynamic>.from(row as Map),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(userText(context, 'Close', 'അടയ്ക്കുക')),
      ),
    ],
  );
}

class _ReferenceDetails extends StatelessWidget {
  const _ReferenceDetails({required this.row});
  final Map<String, dynamic> row;
  static const labels = <String, String>{
    'campaign_id': 'Campaign ID',
    'owner_id': 'Owner ID',
    'owner_email': 'Owner email',
    'type': 'Campaign type',
    'status': 'Status',
    'paused': 'Paused',
    'link': 'Campaign link',
    'instagram_username': 'Instagram username',
    'requested': 'Requested tasks',
    'remaining': 'Remaining tasks',
    'reward_per_task': 'Coins per task',
    'task_instructions': 'Task instructions',
    'created_at': 'Created (local time)',
    'pending_submissions': 'Current pending claims',
    'approved_submissions': 'Current approved claims',
    'rejected_submissions': 'Current rejected claims',
    'transaction_id': 'Transaction ID',
    'user_id': 'User ID',
    'user_email': 'User email',
    'amount': 'Amount (coins)',
    'reason': 'Reason',
    'transfer_id': 'Transfer ID',
    'transfer_sender_id': 'Sender ID',
    'transfer_recipient_id': 'Recipient ID',
    'transfer_recipient_wallet': 'Recipient wallet',
    'transfer_amount': 'Transfer amount (coins)',
    'purchase_id': 'Purchase ID',
    'purchase_plan': 'Purchase plan',
    'purchase_coins': 'Purchased coins',
    'purchase_amount_paise': 'Purchase amount (paise)',
    'purchase_currency': 'Currency',
    'purchase_status': 'Purchase status',
    'purchase_created_at': 'Purchase created (local time)',
    'purchase_credited_at': 'Credited (local time)',
    'sender_id': 'Sender ID',
    'recipient_wallet': 'Recipient wallet',
    'recipient_name': 'Recipient name',
    'payment_amount': 'Attempted amount (coins)',
    'payment_status': 'Payment status',
    'failure_code': 'Failure reason',
  };

  String value(String key, Object? raw) {
    if (raw == null) return '—';
    if (key.endsWith('_at')) {
      return DateTime.tryParse(raw.toString())?.toLocal().toString() ??
          raw.toString();
    }
    if (raw is bool) return raw ? 'Yes' : 'No';
    return raw.toString();
  }

  @override
  Widget build(BuildContext context) {
    final raw = row['details'];
    final details = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row['kind'] == 'campaign'
                  ? userText(context, 'Campaign', 'Campaign')
                  : row['kind'] == 'payment'
                  ? userText(context, 'Payment', 'Payment')
                  : userText(context, 'Transaction', 'Transaction'),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final entry in labels.entries)
              if (details.containsKey(entry.key))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.value,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      SelectableText(value(entry.key, details[entry.key])),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
