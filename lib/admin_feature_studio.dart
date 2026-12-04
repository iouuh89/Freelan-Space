import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const audienceFeatures = <String>{
  'task_search',
  'guided_task',
  'screenshot_editing',
  'notification_filters',
  'saved_filters',
  'campaign_copy',
  'resubmit_help',
  'submission_waiting',
  'offline_view',
};

class AdminFeatureStudio extends StatelessWidget {
  const AdminFeatureStudio({
    super.key,
    required this.client,
    required this.names,
    required this.canEdit,
    required this.onChanged,
  });
  final SupabaseClient client;
  final Map<String, String> names;
  final bool canEdit;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final tools = <(String, String, IconData, Widget)>[
      (
        'Usage report',
        'See recorded interactions',
        Icons.insights,
        _UsageDialog(client: client, names: names),
      ),
      (
        'Schedule',
        'Plan feature changes',
        Icons.calendar_month_outlined,
        _ScheduleDialog(
          client: client,
          names: names,
          canEdit: canEdit,
          onChanged: onChanged,
        ),
      ),
      (
        'Audience',
        'Choose who sees a feature',
        Icons.groups_outlined,
        _AudienceDialog(client: client, names: names, canEdit: canEdit),
      ),
      (
        'Change history',
        'Review feature changes',
        Icons.history,
        _HistoryDialog(client: client, names: names),
      ),
      (
        'Bulk controls',
        'Update selected features',
        Icons.playlist_add_check,
        _BulkDialog(
          client: client,
          names: names,
          canEdit: canEdit,
          onChanged: onChanged,
        ),
      ),
      (
        'Snapshots',
        'Save or restore settings',
        Icons.bookmarks_outlined,
        _SnapshotsDialog(
          client: client,
          canEdit: canEdit,
          onChanged: onChanged,
        ),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Feature studio',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 5),
        const Text('Plan changes and review feature activity.'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 850
                ? 3
                : constraints.maxWidth >= 480
                ? 2
                : 1;
            final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final tool in tools)
                  SizedBox(
                    width: width,
                    child: Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => tool.$4,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xffeee8ff),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  tool.$3,
                                  color: const Color(0xff6435c8),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      tool.$1,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      tool.$2,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right, size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

Widget _close(BuildContext context) => TextButton(
  onPressed: () => Navigator.pop(context),
  child: const Text('Close'),
);
String _date(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')
        ?.toLocal()
        .toString()
        .substring(0, 16) ??
    '—';

class _UsageDialog extends StatefulWidget {
  const _UsageDialog({required this.client, required this.names});
  final SupabaseClient client;
  final Map<String, String> names;
  @override
  State<_UsageDialog> createState() => _UsageDialogState();
}

class _UsageDialogState extends State<_UsageDialog> {
  late Future<dynamic> data = widget.client.rpc('admin_user_feature_usage');
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Feature usage'),
    content: SizedBox(
      width: 560,
      height: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Unique signed-in users with recorded accesses or actions in the last 30 UTC days. Counts may miss offline or older app activity.',
          ),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder<dynamic>(
              future: data,
              builder: (context, snap) {
                if (snap.hasError) {
                  return const Text(
                    'Unable to load usage. Check the migration and retry.',
                  );
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snap.data as List;
                return ListView(
                  children: [
                    for (final row in rows)
                      ListTile(
                        title: Text(
                          widget.names[row['feature_key']] ??
                              row['feature_key'].toString(),
                        ),
                        trailing: Text(
                          row['tracked'] == true
                              ? '${row['users']} users'
                              : 'Not tracked',
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [_close(context)],
  );
}

class _HistoryDialog extends StatefulWidget {
  const _HistoryDialog({required this.client, required this.names});
  final SupabaseClient client;
  final Map<String, String> names;
  @override
  State<_HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<_HistoryDialog> {
  String? keyName;
  late Future<dynamic> data = fetch();
  Future<dynamic> fetch() => widget.client.rpc(
    'admin_user_feature_history',
    params: {'p_key': keyName},
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change history'),
    content: SizedBox(
      width: 560,
      height: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'On/off and audience changes recorded after the migration. Up to the latest 100 entries.',
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: keyName,
            decoration: const InputDecoration(labelText: 'Feature'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All features')),
              for (final e in widget.names.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() {
              keyName = v;
              data = fetch();
            }),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder<dynamic>(
              future: data,
              builder: (context, snap) {
                if (snap.hasError) return const Text('Unable to load history.');
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snap.data as List;
                if (rows.isEmpty) return const Text('No changes recorded.');
                return ListView(
                  children: [
                    for (final row in rows)
                      ListTile(
                        title: Text(
                          widget.names[row['feature_key']] ??
                              row['feature_key'].toString(),
                        ),
                        subtitle: Text(
                          '${row['change_kind'] == 'audience' ? '${row['old_audience']} → ${row['new_audience']}' : '${row['old_enabled'] == true ? 'Enabled' : 'Disabled'} → ${row['new_enabled'] == true ? 'Enabled' : 'Disabled'}'} · ${row['source']}\n${_date(row['changed_at'])} · ${row['actor_id'] ?? 'Unknown administrator'}',
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [_close(context)],
  );
}

class _BulkDialog extends StatefulWidget {
  const _BulkDialog({
    required this.client,
    required this.names,
    required this.canEdit,
    required this.onChanged,
  });
  final SupabaseClient client;
  final Map<String, String> names;
  final bool canEdit;
  final Future<void> Function() onChanged;
  @override
  State<_BulkDialog> createState() => _BulkDialogState();
}

class _BulkDialogState extends State<_BulkDialog> {
  final selected = <String>{};
  bool busy = false;
  String? message;
  Future<void> apply(bool enabled) async {
    if (selected.isEmpty || busy) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Apply feature changes?'),
        content: Text(
          '${enabled ? 'Enable' : 'Disable'} ${selected.length} selected features? Pending schedules for them will be cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.client.rpc(
        'admin_bulk_user_features',
        params: {'p_keys': selected.toList(), 'p_enabled': enabled},
      );
      await widget.onChanged();
      if (mounted) {
        setState(() {
          selected.clear();
          message = 'Features updated.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Unable to update features.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Bulk controls'),
    content: SizedBox(
      width: 550,
      height: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${selected.length} selected'),
          if (!widget.canEdit) const Text('View-only access.'),
          if (message != null) Text(message!),
          Expanded(
            child: ListView(
              children: [
                for (final e in widget.names.entries)
                  CheckboxListTile(
                    title: Text(e.value),
                    value: selected.contains(e.key),
                    onChanged: widget.canEdit && !busy
                        ? (v) => setState(() {
                            if (v == true) {
                              selected.add(e.key);
                            } else {
                              selected.remove(e.key);
                            }
                          })
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      _close(context),
      if (widget.canEdit) ...[
        TextButton(
          onPressed: selected.isEmpty || busy ? null : () => apply(false),
          child: const Text('Disable selected'),
        ),
        FilledButton(
          onPressed: selected.isEmpty || busy ? null : () => apply(true),
          child: const Text('Enable selected'),
        ),
      ],
    ],
  );
}

class _AudienceDialog extends StatefulWidget {
  const _AudienceDialog({
    required this.client,
    required this.names,
    required this.canEdit,
  });
  final SupabaseClient client;
  final Map<String, String> names;
  final bool canEdit;
  @override
  State<_AudienceDialog> createState() => _AudienceDialogState();
}

class _AudienceDialogState extends State<_AudienceDialog> {
  late String keyName = audienceFeatures.first;
  String? audience;
  bool busy = false;
  String? message;
  late Future<dynamic> data = widget.client.rpc('admin_user_feature_audiences');
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Audience visibility'),
    content: SizedBox(
      width: 520,
      child: FutureBuilder<dynamic>(
        future: data,
        builder: (context, snap) {
          if (snap.hasError) return const Text('Unable to load audiences.');
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data as List;
          final current =
              rows
                  .where((r) => r['feature_key'] == keyName)
                  .map((r) => r['audience'] as String)
                  .firstOrNull ??
              'all';
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Limit visibility for supported interface features. Server permissions remain unchanged.',
              ),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: keyName,
                decoration: const InputDecoration(labelText: 'Feature'),
                items: [
                  for (final k in audienceFeatures)
                    DropdownMenuItem(
                      value: k,
                      child: Text(widget.names[k] ?? k),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      keyName = v;
                      audience = null;
                      message = null;
                    });
                  }
                },
              ),
              Text(
                'Current: ${current == 'all' ? 'All users' : 'New users (30 days)'}',
              ),
              DropdownButtonFormField<String>(
                key: ValueKey(keyName),
                initialValue: current,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Set audience'),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All users')),
                  DropdownMenuItem(
                    value: 'new_30_days',
                    child: Text('New users (30 days)'),
                  ),
                ],
                onChanged: widget.canEdit && !busy
                    ? (v) {
                        if (v != null) setState(() => audience = v);
                      }
                    : null,
              ),
              if (message != null) Text(message!),
            ],
          );
        },
      ),
    ),
    actions: [
      _close(context),
      if (widget.canEdit)
        FilledButton(
          onPressed: busy || audience == null
              ? null
              : () async {
                  setState(() {
                    busy = true;
                    message = null;
                  });
                  try {
                    await widget.client.rpc(
                      'admin_set_user_feature_audience',
                      params: {'p_key': keyName, 'p_audience': audience},
                    );
                    if (mounted) {
                      setState(() {
                        data = widget.client.rpc(
                          'admin_user_feature_audiences',
                        );
                        message = 'Audience saved.';
                      });
                    }
                  } catch (_) {
                    if (mounted) {
                      setState(() => message = 'Unable to save audience.');
                    }
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: const Text('Save audience'),
        ),
    ],
  );
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({
    required this.client,
    required this.names,
    required this.canEdit,
    required this.onChanged,
  });
  final SupabaseClient client;
  final Map<String, String> names;
  final bool canEdit;
  final Future<void> Function() onChanged;
  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late String keyName = widget.names.keys.first;
  bool enabled = true, busy = false;
  DateTime? when;
  String? message;
  late Future<dynamic> data = widget.client.rpc('admin_user_feature_schedules');
  Future<void> chooseDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now),
    );
    if (time != null && mounted) {
      setState(
        () => when = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> schedule() async {
    if (when == null || !when!.isAfter(DateTime.now())) {
      setState(() => message = 'Select a future date and time.');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.client.rpc(
        'admin_schedule_user_feature',
        params: {
          'p_key': keyName,
          'p_enabled': enabled,
          'p_at': when!.toUtc().toIso8601String(),
        },
      );
      if (mounted) {
        setState(() {
          data = widget.client.rpc('admin_user_feature_schedules');
          message = 'Change scheduled.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Unable to schedule. Check the scheduler and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cancel(String id) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.client.rpc(
        'admin_cancel_user_feature_schedule',
        params: {'p_id': id},
      );
      if (mounted) {
        setState(() {
          data = widget.client.rpc('admin_user_feature_schedules');
          message = 'Schedule cancelled.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Unable to cancel schedule.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Scheduled changes'),
    content: SizedBox(
      width: 560,
      height: 520,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Times use your device time zone. Scheduling requires the database scheduler; manual changes cancel a pending schedule for that feature.',
          ),
          if (widget.canEdit) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: keyName,
              decoration: const InputDecoration(labelText: 'Feature'),
              items: [
                for (final e in widget.names.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) setState(() => keyName = v);
                    },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(enabled ? 'Enable' : 'Disable'),
              value: enabled,
              onChanged: busy ? null : (v) => setState(() => enabled = v),
            ),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : chooseDate,
                  icon: const Icon(Icons.event),
                  label: Text(
                    when == null
                        ? 'Select date and time'
                        : _date(when!.toIso8601String()),
                  ),
                ),
                FilledButton(
                  onPressed: busy ? null : schedule,
                  child: const Text('Schedule'),
                ),
              ],
            ),
          ],
          if (message != null) Text(message!),
          const Divider(),
          Text(
            'Pending schedules',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Expanded(
            child: FutureBuilder<dynamic>(
              future: data,
              builder: (context, snap) {
                if (snap.hasError) {
                  return const Text('Unable to load schedules.');
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snap.data as List;
                if (rows.isEmpty) return const Text('No pending schedules.');
                return ListView(
                  children: [
                    for (final row in rows)
                      ListTile(
                        title: Text(
                          widget.names[row['feature_key']] ??
                              row['feature_key'].toString(),
                        ),
                        subtitle: Text(
                          '${row['enabled'] == true ? 'Enable' : 'Disable'} · ${_date(row['scheduled_at'])}${row['scheduler_ready'] == true ? '' : '\nScheduler unavailable'}',
                        ),
                        trailing: widget.canEdit
                            ? IconButton(
                                tooltip: 'Cancel schedule',
                                onPressed: busy
                                    ? null
                                    : () => cancel(row['id'] as String),
                                icon: const Icon(Icons.close),
                              )
                            : null,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [_close(context)],
  );
}

class _SnapshotsDialog extends StatefulWidget {
  const _SnapshotsDialog({
    required this.client,
    required this.canEdit,
    required this.onChanged,
  });
  final SupabaseClient client;
  final bool canEdit;
  final Future<void> Function() onChanged;
  @override
  State<_SnapshotsDialog> createState() => _SnapshotsDialogState();
}

class _SnapshotsDialogState extends State<_SnapshotsDialog> {
  final name = TextEditingController();
  bool busy = false;
  String? message;
  late Future<dynamic> data = widget.client.rpc('admin_user_feature_snapshots');
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> run(
    String rpc,
    Map<String, dynamic> params,
    String success,
  ) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.client.rpc(rpc, params: params);
      await widget.onChanged();
      if (mounted) {
        setState(() {
          data = widget.client.rpc('admin_user_feature_snapshots');
          message = success;
        });
      }
    } catch (_) {
      if (mounted) setState(() => message = 'Unable to update snapshots.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirmRestore(String id, String label) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore snapshot?'),
        content: Text(
          'Restore feature on/off settings from "$label"? Pending schedules for these features will be cancelled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      await run('admin_restore_user_feature_snapshot', {
        'p_id': id,
      }, 'Snapshot restored.');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Settings snapshots'),
    content: SizedBox(
      width: 560,
      height: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Snapshots contain on/off and audience settings. Schedules and reward amounts are not included.',
          ),
          if (widget.canEdit)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: name,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Snapshot name',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (name.text.trim().isEmpty) {
                            setState(() => message = 'Enter a snapshot name.');
                            return;
                          }
                          await run('admin_save_user_feature_snapshot', {
                            'p_name': name.text.trim(),
                          }, 'Snapshot saved.');
                        },
                  child: const Text('Save'),
                ),
              ],
            ),
          if (message != null) Text(message!),
          Expanded(
            child: FutureBuilder<dynamic>(
              future: data,
              builder: (context, snap) {
                if (snap.hasError) {
                  return const Text('Unable to load snapshots.');
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snap.data as List;
                if (rows.isEmpty) return const Text('No saved snapshots.');
                return ListView(
                  children: [
                    for (final row in rows)
                      ListTile(
                        title: Text(row['name'] as String),
                        subtitle: Text(_date(row['created_at'])),
                        trailing: widget.canEdit
                            ? Wrap(
                                children: [
                                  IconButton(
                                    tooltip: 'Restore snapshot',
                                    onPressed: busy
                                        ? null
                                        : () => confirmRestore(
                                            row['id'] as String,
                                            row['name'] as String,
                                          ),
                                    icon: const Icon(Icons.restore),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete snapshot',
                                    onPressed: busy
                                        ? null
                                        : () async {
                                            final yes = await showDialog<bool>(
                                              context: context,
                                              builder: (c) => AlertDialog(
                                                title: const Text(
                                                  'Delete snapshot?',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(c, false),
                                                    child: const Text('Cancel'),
                                                  ),
                                                  FilledButton(
                                                    onPressed: () =>
                                                        Navigator.pop(c, true),
                                                    child: const Text('Delete'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (yes == true && mounted) {
                                              await run(
                                                'admin_delete_user_feature_snapshot',
                                                {'p_id': row['id']},
                                                'Snapshot deleted.',
                                              );
                                            }
                                          },
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              )
                            : null,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [_close(context)],
  );
}

const _featureDescriptions = <String, String>{
  'task_search': 'Lets users search and sort available tasks.',
  'review_reminders': 'Sends reminders for submissions awaiting review.',
  'submission_appeals': 'Lets users appeal eligible rejected submissions.',
  'coin_summary': 'Shows the weekly coin summary on Home.',
  'campaign_insights': 'Shows review and approval insights for campaigns.',
  'notification_controls': 'Lets users choose notification categories.',
  'guided_task': 'Displays guidance for a user’s first task.',
  'daily_bonus': 'Enables the daily check-in reward.',
  'achievement_badges': 'Shows achievement badges and configured rewards.',
  'campaign_drafts': 'Lets users save and reload campaign drafts.',
  'coin_goal': 'Lets users set an informational coin goal.',
  'wallet_statement': 'Lets users view and share wallet statements.',
  'saved_task_alerts': 'Alerts users when saved tasks close.',
  'support_reference':
      'Lets users reference eligible transactions or campaigns in support.',
  'login_alerts': 'Sends alerts for supported sign-in events.',
  'referral_links': 'Enables referral links.',
  'notification_shortcuts': 'Lets supported notifications open related pages.',
  'campaign_pause': 'Lets campaign owners pause and resume campaigns.',
  'saved_filters': 'Lets users save task filters.',
  'bonus_coupons': 'Enables redemption of bonus coupons.',
  'quiet_hours': 'Lets users choose quiet hours for push notifications.',
  'device_sessions': 'Lets users view and manage device sessions.',
  'offline_view': 'Shows available cached wallet information offline.',
  'weekly_challenges': 'Enables weekly challenges and configured rewards.',
  'resubmit_help': 'Shows help for eligible resubmissions.',
  'saved_task_reminders': 'Lets users schedule reminders for saved tasks.',
  'monthly_coin_insights': 'Shows monthly coin insights.',
  'campaign_copy': 'Lets campaign owners start from an existing campaign.',
  'campaign_progress_alerts': 'Provides campaign progress alerts.',
  'low_balance_alerts': 'Provides configurable low-balance alerts.',
  'editable_help': 'Displays published administrator-managed help articles.',
  'task_instructions': 'Lets campaign owners add task instructions.',
  'screenshot_editing': 'Enables screenshot crop and blur tools.',
  'submission_waiting': 'Shows how long a submission has waited.',
  'report_tracking': 'Lets users follow submitted reports.',
  'notification_filters': 'Lets users filter notifications.',
  'saved_task_notes': 'Lets users keep private notes on saved tasks.',
  'preferred_task_alerts': 'Alerts users about selected task categories.',
  'spending_insights': 'Shows coin spending insights.',
};

const _featureRelatedControls = <String, String>{
  'daily_bonus': 'Reward amounts',
  'achievement_badges': 'Reward amounts',
  'weekly_challenges': 'Weekly challenge settings',
  'bonus_coupons': 'Bonus coupons',
  'editable_help': 'Help articles',
  'campaign_progress_alerts': 'User notification preferences',
  'low_balance_alerts': 'User notification preferences',
};

Future<void> showUserFeatureDetails(
  BuildContext context,
  String key,
  String title,
  String category,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _featureDescriptions[key] ?? 'Controls this user-facing feature.',
          ),
          const SizedBox(height: 16),
          Text('Category: $category'),
          if (_featureRelatedControls.containsKey(key)) ...[
            const SizedBox(height: 8),
            Text('Related control: ${_featureRelatedControls[key]}'),
          ],
          if ({
            'review_reminders',
            'saved_task_reminders',
            'preferred_task_alerts',
          }.contains(key)) ...[
            const SizedBox(height: 8),
            const Text(
              'Reminders and alerts may require the corresponding scheduled database job.',
            ),
          ],
          if (audienceFeatures.contains(key)) ...[
            const SizedBox(height: 8),
            const Text(
              'Audience visibility can be configured in Feature studio.',
            ),
          ],
        ],
      ),
    ),
    actions: [_close(context)],
  ),
);
