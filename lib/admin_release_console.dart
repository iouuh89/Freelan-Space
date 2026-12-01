import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_design.dart';
import 'admin_notifications.dart';
import 'admin_operations.dart';
import 'admin_release_audience.dart';

class ReleaseDashboard extends StatelessWidget {
  const ReleaseDashboard({super.key, required this.future});
  final Future<List<Map<String, dynamic>>> future;
  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Unable to load the dashboard. Refresh and check access.',
                ),
              ),
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          if (snapshot.data!.isEmpty) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No releases published yet.'),
              ),
            );
          }
          final r = snapshot.data!.first;
          final metrics = [
            ('VERSION', '${r['version_name']}', Icons.android),
            ('BUILD', '${r['version_code']}', Icons.tag),
            (
              'AUDIENCE',
              r['target_user_id'] == null
                  ? 'All active users'
                  : 'Selected users',
              Icons.people_outline,
            ),
            (
              'UPDATED (REPORTED)',
              '${r['updated_count']} / ${r['audience_count']}',
              Icons.verified_outlined,
            ),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final m in metrics)
                    SizedBox(
                      width: 240,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(m.$3, color: adminAccent),
                              const SizedBox(height: 18),
                              Text(
                                m.$1,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xff756a8d),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                m.$2,
                                style: const TextStyle(
                                  fontSize: 20,
                                  color: adminText,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Latest published build. Reports count active audience members who opened the app online on this build or newer; older apps may not report.',
              ),
            ],
          );
        },
      );
}

class ReleaseAudit extends StatelessWidget {
  const ReleaseAudit({super.key, required this.future});
  final Future<List<Map<String, dynamic>>> future;
  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text(
          'Unable to load audit activity. Refresh and check access.',
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      if (snapshot.data!.isEmpty) {
        return const Text('No release activity recorded yet.');
      }
      return Column(
        children: [
          for (final row in snapshot.data!)
            Card(
              child: ListTile(
                leading: const Icon(Icons.history, color: adminAccent),
                title: Text('${row['action']}'),
                subtitle: Text(
                  '${row['actor']} · ${row['event_at']}\n${row['details'] ?? ''}',
                ),
                isThreeLine: true,
              ),
            ),
        ],
      );
    },
  );
}

class AddReleaseRecipient extends StatefulWidget {
  const AddReleaseRecipient({
    super.key,
    required this.client,
    required this.releaseId,
    required this.enabled,
    required this.onAdded,
  });
  final SupabaseClient client;
  final String releaseId;
  final bool enabled;
  final VoidCallback onAdded;
  @override
  State<AddReleaseRecipient> createState() => _AddReleaseRecipientState();
}

class _AddReleaseRecipientState extends State<AddReleaseRecipient> {
  Map<String, dynamic>? selected;
  bool busy = false;
  String? message;
  Future<void> add() async {
    if (selected?['id'] == null) {
      setState(() => message = 'Search and select a member first.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add release recipient?'),
        content: Text(
          'This build will be offered to ${selected!['email']}. Earlier recipients retain access.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Add member'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (!await verifyAdminMfa(context, widget.client)) return;
      await widget.client.rpc(
        'admin_add_release_recipient',
        params: {'p_release': widget.releaseId, 'p_user': selected!['id']},
      );
      if (mounted) {
        setState(() => message = 'Recipient added.');
        widget.onAdded();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Could not add recipient. Refresh history and check member access and newer releases.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Expand rollout'),
    subtitle: const Text('Add selected members to this release'),
    leading: const Icon(Icons.group_add_outlined),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: AdminReleaseAudience(
          gateway: SupabaseAdminNotificationGateway(widget.client),
          enabled: widget.enabled && !busy,
          onChanged: (v) => setState(() => selected = v),
        ),
      ),
      FilledButton.tonal(
        onPressed: widget.enabled && !busy ? add : null,
        child: const Text('Add selected member'),
      ),
      if (message != null)
        Padding(padding: const EdgeInsets.all(8), child: Text(message!)),
    ],
  );
}
