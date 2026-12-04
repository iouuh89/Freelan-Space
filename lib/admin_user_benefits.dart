import 'engagement_benefits.dart';
import 'admin_feature_studio.dart';
import 'admin_coupons.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminUserBenefitsPage extends StatefulWidget {
  const AdminUserBenefitsPage({
    super.key,
    required this.client,
    required this.canEdit,
  });
  final SupabaseClient client;
  final bool canEdit;
  @override
  State<AdminUserBenefitsPage> createState() => _AdminUserBenefitsPageState();
}

class _AdminUserBenefitsPageState extends State<AdminUserBenefitsPage> {
  static const names = {
    'task_search': 'Task search and sorting',
    'review_reminders': 'Pending review reminders',
    'submission_appeals': 'Submission appeals',
    'coin_summary': 'Weekly coin summary',
    'campaign_insights': 'Campaign insights',
    'notification_controls': 'Notification preferences',
    'guided_task': 'Guided first task',
    'daily_bonus': 'Daily check-in bonus',
    'achievement_badges': 'Achievement badges',
    'campaign_drafts': 'Campaign drafts',
    'coin_goal': 'Coin goal',
    'wallet_statement': 'Wallet statement',
    'saved_task_alerts': 'Saved task alerts',
    'support_reference': 'Support references',
    'login_alerts': 'Login alerts',
    'referral_links': 'Referral links',
    'notification_shortcuts': 'Notification shortcuts',
    'campaign_pause': 'Campaign pause and resume',
    'saved_filters': 'Saved task filters',
    'bonus_coupons': 'Bonus coupons',
    'quiet_hours': 'Notification quiet hours',
    'device_sessions': 'Device sessions',
    'offline_view': 'Offline view',
    'weekly_challenges': 'Weekly challenges',
    'resubmit_help': 'Resubmission help',
    'saved_task_reminders': 'Saved task reminders',
    'monthly_coin_insights': 'Monthly coin insights',
    'campaign_copy': 'Campaign copy',
    'campaign_progress_alerts': 'Campaign progress alerts',
    'low_balance_alerts': 'Low balance alerts',
    'editable_help': 'Editable help articles',
    'task_instructions': 'Task instructions',
    'screenshot_editing': 'Screenshot crop and blur',
    'submission_waiting': 'Submission waiting time',
    'report_tracking': 'Report tracking',
    'notification_filters': 'Notification filters',
    'saved_task_notes': 'Private task notes',
    'preferred_task_alerts': 'Preferred task alerts',
    'spending_insights': 'Coin spending insights',
  };
  // Every existing control remains in the list, grouped only for navigation.
  static const categories = <String, List<String>>{
    'Tasks': [
      'task_search',
      'review_reminders',
      'submission_appeals',
      'guided_task',
      'saved_task_alerts',
      'saved_filters',
      'resubmit_help',
      'saved_task_reminders',
      'task_instructions',
      'screenshot_editing',
      'submission_waiting',
      'report_tracking',
      'saved_task_notes',
      'preferred_task_alerts',
    ],
    'Rewards & wallet': [
      'coin_summary',
      'daily_bonus',
      'achievement_badges',
      'coin_goal',
      'wallet_statement',
      'bonus_coupons',
      'weekly_challenges',
      'monthly_coin_insights',
      'low_balance_alerts',
      'spending_insights',
    ],
    'Campaigns': [
      'campaign_insights',
      'campaign_drafts',
      'campaign_pause',
      'campaign_copy',
      'campaign_progress_alerts',
    ],
    'Notifications & security': [
      'notification_controls',
      'login_alerts',
      'notification_shortcuts',
      'quiet_hours',
      'device_sessions',
      'notification_filters',
    ],
    'Support & access': [
      'support_reference',
      'referral_links',
      'offline_view',
      'editable_help',
    ],
  };
  static const categoryIcons = <String, IconData>{
    'Tasks': Icons.checklist_rounded,
    'Rewards & wallet': Icons.account_balance_wallet_outlined,
    'Campaigns': Icons.campaign_outlined,
    'Notifications & security': Icons.notifications_active_outlined,
    'Support & access': Icons.support_agent_outlined,
    'Other': Icons.tune_rounded,
  };
  final search = TextEditingController();
  Map<String, dynamic>? settings;
  String? error;
  String query = '', category = 'All', status = 'All';
  bool busy = false;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Map<String, List<MapEntry<String, String>>> get filteredFeatures {
    final groups = <String, List<MapEntry<String, String>>>{};
    for (final entry in names.entries) {
      final group =
          categories.entries
              .where((g) => g.value.contains(entry.key))
              .map((g) => g.key)
              .firstOrNull ??
          'Other';
      final enabled = settings![entry.key] == true;
      if ((category != 'All' && category != group) ||
          (status == 'Enabled' && !enabled) ||
          (status == 'Disabled' && enabled) ||
          (!entry.value.toLowerCase().contains(query) &&
              !entry.key.contains(query))) {
        continue;
      }
      groups.putIfAbsent(group, () => []).add(entry);
    }
    return groups;
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await widget.client.rpc('admin_user_feature_settings');
      if (mounted) {
        setState(() {
          settings = Map<String, dynamic>.from(value as Map);
          error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Unable to load feature controls.');
    }
  }

  Future<void> change(String key, bool enabled) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.client.rpc(
        'admin_set_user_feature',
        params: {'p_key': key, 'p_enabled': enabled},
      );
      await load();
    } catch (_) {
      if (mounted) setState(() => error = 'Unable to save. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = settings != null;
    final enabled = loaded
        ? names.keys.where((key) => settings![key] == true).length
        : 0;
    final groups = loaded
        ? filteredFeatures
        : <String, List<MapEntry<String, String>>>{};
    final shown = groups.values.fold<int>(
      0,
      (total, entries) => total + entries.length,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('User feature controls'),
        actions: [
          IconButton(
            tooltip: 'Refresh feature controls',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xff31117e), Color(0xff7144cf)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'USER EXPERIENCE',
                      style: TextStyle(
                        color: Color(0xffe1d4ff),
                        fontSize: 11,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'User features',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Manage the tools and benefits available across the user app.',
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _FeatureMetric(
                          label: 'Total features',
                          value: loaded ? '${names.length}' : '—',
                        ),
                        _FeatureMetric(
                          label: 'Enabled',
                          value: loaded ? '$enabled' : '—',
                        ),
                        _FeatureMetric(
                          label: 'Disabled',
                          value: loaded ? '${names.length - enabled}' : '—',
                        ),
                        _FeatureMetric(
                          label: 'Access',
                          value: widget.canEdit ? 'Editor' : 'View only',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              AdminFeatureStudio(
                client: widget.client,
                names: names,
                canEdit: widget.canEdit,
                onChanged: load,
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Feature library',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Find a feature and manage its availability.',
                        ),
                      ],
                    ),
                  ),
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final searchField = TextField(
                            controller: search,
                            onChanged: (v) =>
                                setState(() => query = v.trim().toLowerCase()),
                            decoration: InputDecoration(
                              labelText: 'Search features',
                              prefixIcon: const Icon(Icons.search),
                              border: const OutlineInputBorder(),
                              suffixIcon: query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () => setState(() {
                                        search.clear();
                                        query = '';
                                      }),
                                      icon: const Icon(Icons.clear),
                                    ),
                            ),
                          );
                          final statusField = DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: status,
                            decoration: const InputDecoration(
                              labelText: 'Status',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'All',
                                child: Text('All statuses'),
                              ),
                              DropdownMenuItem(
                                value: 'Enabled',
                                child: Text('Enabled'),
                              ),
                              DropdownMenuItem(
                                value: 'Disabled',
                                child: Text('Disabled'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) setState(() => status = value);
                            },
                          );
                          if (constraints.maxWidth < 550) {
                            return Column(
                              children: [
                                searchField,
                                const SizedBox(height: 12),
                                statusField,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: searchField),
                              const SizedBox(width: 12),
                              SizedBox(width: 180, child: statusField),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final value in ['All', ...categories.keys])
                            ChoiceChip(
                              label: Text(value),
                              selected: category == value,
                              onSelected: (_) =>
                                  setState(() => category = value),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Card(
                    child: ListTile(
                      title: Text(error!),
                      trailing: TextButton(
                        onPressed: busy ? null : load,
                        child: const Text('Retry'),
                      ),
                    ),
                  ),
                ),
              if (!loaded && error == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (loaded) ...[
                Text(
                  'Showing $shown of ${names.length} features',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (groups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('No features match these filters.'),
                  ),
                for (final group in groups.entries) ...[
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Icon(
                        categoryIcons[group.key],
                        color: const Color(0xff6435c8),
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          group.key,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '${group.value.length}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 780 ? 2 : 1;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final entry in group.value)
                            SizedBox(
                              width: width,
                              child: Card(
                                margin: EdgeInsets.zero,
                                child: SwitchListTile(
                                  secondary: IconButton(
                                    tooltip: 'Feature details',
                                    onPressed: () => showUserFeatureDetails(
                                      context,
                                      entry.key,
                                      entry.value,
                                      group.key,
                                    ),
                                    icon: const Icon(Icons.info_outline),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 5,
                                  ),
                                  title: Text(
                                    entry.value,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    settings![entry.key] == true
                                        ? 'Enabled'
                                        : 'Disabled',
                                  ),
                                  value: settings![entry.key] == true,
                                  onChanged: widget.canEdit && !busy
                                      ? (value) => change(entry.key, value)
                                      : null,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
              const SizedBox(height: 32),
              Text(
                'Additional settings',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              const Text(
                'Configure challenges, help articles, coupons and rewards.',
              ),
              const SizedBox(height: 12),
              AdminEngagementSettings(
                client: widget.client,
                canEdit: widget.canEdit,
              ),
              AdminCoupons(client: widget.client, canEdit: widget.canEdit),
              BenefitRewardSettings(
                client: widget.client,
                canEdit: widget.canEdit,
              ),
              const SizedBox(height: 16),
              const Text('Reminders require the scheduled database job.'),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeatureMetric extends StatelessWidget {
  const _FeatureMetric({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Container(
    width: 140,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white70)),
      ],
    ),
  );
}

class BenefitRewardSettings extends StatefulWidget {
  const BenefitRewardSettings({
    super.key,
    required this.client,
    required this.canEdit,
  });
  final SupabaseClient client;
  final bool canEdit;
  @override
  State<BenefitRewardSettings> createState() => _BenefitRewardSettingsState();
}

class _BenefitRewardSettingsState extends State<BenefitRewardSettings> {
  static const labels = {
    'daily_amount': 'Coins per daily check-in',
    'daily_limit': 'Maximum daily bonus coins (UTC)',
    'badge_5': 'Bonus for 5 approvals',
    'badge_10': 'Bonus for 10 approvals',
    'badge_25': 'Bonus for 25 approvals',
  };
  final values = <String, TextEditingController>{};
  bool loading = true, busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    for (final key in labels.keys) {
      values[key] = TextEditingController();
    }
    load();
  }

  Future<void> load() async {
    try {
      final result = await widget.client.rpc('admin_benefit_rewards') as Map;
      if (!mounted) return;
      for (final key in labels.keys) {
        values[key]!.text = '${result[key]}';
      }
      setState(() {
        loading = false;
        message = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          message = 'Unable to load reward settings.';
        });
      }
    }
  }

  Future<void> save() async {
    final parsed = {
      for (final entry in values.entries)
        entry.key: int.tryParse(entry.value.text),
    };
    if (parsed.values.any((v) => v == null || v < 0) ||
        parsed['daily_limit']! > 1000000 ||
        labels.keys
            .where((k) => k != 'daily_limit')
            .any((k) => parsed[k]! > 10000)) {
      setState(() => message = 'Enter valid whole numbers.');
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.client.rpc(
        'admin_set_benefit_rewards',
        params: {
          for (final entry in parsed.entries) 'p_${entry.key}': entry.value,
        },
      );
      if (mounted) setState(() => message = 'Reward settings saved.');
    } catch (_) {
      if (mounted) setState(() => message = 'Unable to save reward settings.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final value in values.values) {
      value.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reward amounts',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'The daily cap limits total coins credited to all users per UTC day. Badge bonus 0 disables its coin reward.',
          ),
          if (loading)
            const CircularProgressIndicator()
          else ...[
            for (final entry in labels.entries)
              TextField(
                controller: values[entry.key],
                enabled: widget.canEdit && !busy,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: entry.value),
              ),
            if (widget.canEdit)
              FilledButton(
                onPressed: busy ? null : save,
                child: const Text('Save reward settings'),
              ),
          ],
          if (message != null) Text(message!),
          if (!loading && message == 'Unable to load reward settings.')
            TextButton(onPressed: load, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
