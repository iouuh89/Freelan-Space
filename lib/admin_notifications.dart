import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'admin_destination.dart';
import 'home_slides.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _t(BuildContext context, String en, String ml) =>
    Localizations.localeOf(context).languageCode == 'ml' ? ml : en;

String notificationHistoryCsv(List<Map<String, dynamic>> items) {
  String cell(Object? raw) {
    var value = raw?.toString() ?? '';
    if (RegExp(r'^[\s]*[=+@-]').hasMatch(value)) value = "'$value";
    return '"${value.replaceAll('"', '""')}"';
  }

  final csv = StringBuffer(
    'Title,Message,Channel,Audience,Status,Scheduled UTC,Recipients,Queued,Sent,Failed,Read,Clicks\r\n',
  );
  for (final item in items) {
    final payload = item['payload'] as Map;
    final message = (payload['translations'] as Map)['en'] as Map;
    csv.writeln(
      [
        message['title'],
        message['body'],
        payload['channel'],
        payload['audience'],
        item['status'],
        item['scheduled_at'],
        item['recipient_count'],
        item['queued'],
        item['sent'],
        item['failed'],
        item['read_count'],
        item['click_count'],
      ].map(cell).join(','),
    );
  }
  return csv.toString();
}

abstract class AdminNotificationGateway {
  Future<List<Map<String, dynamic>>> search(String query, int offset);
  Future<Map<String, dynamic>> pushReadiness(String? target);
  Future<int> send(
    String requestId,
    String? target,
    String title,
    String body, {
    bool inApp = true,
    bool push = true,
  });
}

abstract class AdvancedAdminNotificationGateway {
  Future<Map<String, dynamic>> audienceStats(
    String audience,
    List<String> users,
  );
  Future<Map<String, dynamic>> submitCampaign(
    String requestId,
    Map<String, dynamic> payload,
    DateTime? schedule,
  );
  Future<List<Map<String, dynamic>>> history();
  Future<void> cancelCampaign(String id);
  Future<List<Map<String, dynamic>>> savedItems(String kind);
  Future<void> saveItem(
    String? id,
    String kind,
    String name,
    Map<String, dynamic> payload,
  );
  Future<void> deleteItem(String id);
}

abstract class NotificationAudienceRulesGateway {
  Future<Map<String, dynamic>> replaceScheduled(
    String id,
    String requestId,
    Map<String, dynamic> payload,
    DateTime schedule,
  );
  Future<Map<String, dynamic>> audienceStatsWithRules(
    Map<String, dynamic> payload,
  );
}

abstract class NotificationMediaGateway {
  Future<String> uploadNotificationImage(Uint8List bytes, String mime);
  String notificationImageUrl(String path);
}

class SupabaseAdminNotificationGateway
    implements
        AdminNotificationGateway,
        AdvancedAdminNotificationGateway,
        NotificationAudienceRulesGateway,
        NotificationMediaGateway {
  const SupabaseAdminNotificationGateway(this.client);
  final SupabaseClient client;
  @override
  Future<List<Map<String, dynamic>>> search(String query, int offset) async =>
      (await client.rpc(
        'admin_notification_users',
        params: {'p_query': query, 'p_offset': offset},
      ) as List).map((row) => Map<String, dynamic>.from(row as Map)).toList();
  @override
  Future<Map<String, dynamic>> pushReadiness(String? target) async =>
      Map<String, dynamic>.from(
        await client.rpc(
          'admin_push_readiness',
          params: {'p_target_user': target},
        ) as Map,
      );
  @override
  Future<int> send(
    String requestId,
    String? target,
    String title,
    String body, {
    bool inApp = true,
    bool push = true,
  }) async => await client.rpc(
    'admin_send_notification_v2',
    params: {
      'p_request_id': requestId,
      'p_target_user': target,
      'p_title': title,
      'p_body': body,
      'p_in_app': inApp,
      'p_push': push,
    },
  ) as int;
  @override
  Future<Map<String, dynamic>> audienceStats(
    String audience,
    List<String> users,
  ) async => Map<String, dynamic>.from(
    await client.rpc(
      'admin_notification_audience_stats',
      params: {'p_audience': audience, 'p_users': users},
    ) as Map,
  );
  @override
  Future<String> uploadNotificationImage(Uint8List bytes, String mime) async {
    final path = '${_requestId()}.${mime == 'image/png' ? 'png' : 'jpg'}';
    await client.storage
        .from('notification-images')
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
    return path;
  }

  @override
  String notificationImageUrl(String path) =>
      client.storage.from('notification-images').getPublicUrl(path);
  @override
  Future<Map<String, dynamic>> replaceScheduled(
    String id,
    String requestId,
    Map<String, dynamic> payload,
    DateTime schedule,
  ) async => Map<String, dynamic>.from(
    await client.rpc(
      'admin_replace_scheduled_notification',
      params: {
        'p_id': id,
        'p_request_id': requestId,
        'p_payload': payload,
        'p_scheduled_at': schedule.toUtc().toIso8601String(),
      },
    ) as Map,
  );
  @override
  Future<Map<String, dynamic>> audienceStatsWithRules(
    Map<String, dynamic> payload,
  ) async => Map<String, dynamic>.from(
    await client.rpc(
      'admin_notification_audience_stats_v2',
      params: {'p_payload': payload},
    ) as Map,
  );
  @override
  Future<Map<String, dynamic>> submitCampaign(
    String requestId,
    Map<String, dynamic> payload,
    DateTime? schedule,
  ) async => Map<String, dynamic>.from(
    await client.rpc(
      'admin_submit_notification_campaign',
      params: {
        'p_request_id': requestId,
        'p_payload': payload,
        'p_scheduled_at': schedule?.toUtc().toIso8601String(),
      },
    ) as Map,
  );
  @override
  Future<List<Map<String, dynamic>>> history() async =>
      (await client.rpc('admin_notification_campaign_history') as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
  @override
  Future<void> cancelCampaign(String id) async {
    await client.rpc(
      'admin_cancel_notification_campaign',
      params: {'p_id': id},
    );
  }

  @override
  Future<List<Map<String, dynamic>>> savedItems(String kind) async =>
      (await client.rpc(
        'admin_notification_saved_items',
        params: {'p_kind': kind},
      ) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  @override
  Future<void> saveItem(
    String? id,
    String kind,
    String name,
    Map<String, dynamic> payload,
  ) async {
    await client.rpc(
      'admin_save_notification_item',
      params: {
        'p_id': id,
        'p_kind': kind,
        'p_name': name,
        'p_payload': payload,
      },
    );
  }

  @override
  Future<void> deleteItem(String id) async {
    await client.rpc('admin_delete_notification_item', params: {'p_id': id});
  }
}

String _requestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 0x40;
  bytes[8] = (bytes[8] & 63) | 0x80;
  final hex = bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class AdminMessageTemplate {
  const AdminMessageTemplate(this.name, this.title, this.body);
  final String name, title, body;
}

const adminMessageTemplates = [
  AdminMessageTemplate(
    'Welcome',
    'Welcome to Freelan Space',
    'Explore tasks, manage your campaigns and discover your wallet in the app.',
  ),
  AdminMessageTemplate(
    'App update',
    'A new app update is available',
    'Open Settings → App updates to check the latest version and see what is new.',
  ),
  AdminMessageTemplate(
    'Maintenance',
    'Scheduled maintenance',
    'We are planning maintenance on [date] from [start time] to [end time] [timezone]. Some features may be unavailable during this time.',
  ),
  AdminMessageTemplate(
    'Campaign reminder',
    'Check your campaigns',
    'Open Campaigns to review your campaign progress and any submissions waiting for your review.',
  ),
  AdminMessageTemplate(
    'Support follow-up',
    'Your support conversation',
    'Open Support in your profile to check the latest messages in your conversation.',
  ),
];

enum AdminNotificationChannel { inApp, push }

class AdminSendNotificationPage extends StatefulWidget {
  const AdminSendNotificationPage({
    super.key,
    required this.gateway,
    required this.canEdit,
    this.initialRecipient,
    this.channel = AdminNotificationChannel.inApp,
    this.onChannelChanged,
  });
  final AdminNotificationGateway gateway;
  final bool canEdit;
  final Map<String, dynamic>? initialRecipient;
  final AdminNotificationChannel channel;
  final ValueChanged<AdminNotificationChannel>? onChannelChanged;
  @override
  State<AdminSendNotificationPage> createState() =>
      _AdminSendNotificationPageState();
}

class _AdminSendNotificationPageState extends State<AdminSendNotificationPage> {
  final query = TextEditingController(),
      title = TextEditingController(),
      body = TextEditingController(),
      actionTarget = TextEditingController();
  bool allUsers = false, loading = false, sending = false;
  bool get inApp => widget.channel == AdminNotificationChannel.inApp;
  bool get push => widget.channel == AdminNotificationChannel.push;
  int offset = 0;
  AdminMessageTemplate? messageTemplate;
  String search = '';
  List<Map<String, dynamic>> users = [];
  Map<String, dynamic>? selected;
  String? error, requestId, lastPayload;
  bool get advanced => widget.gateway is AdvancedAdminNotificationGateway;
  AdvancedAdminNotificationGateway get advancedGateway =>
      widget.gateway as AdvancedAdminNotificationGateway;
  String audience = 'selected', action = '', previewLanguage = 'en';
  String? imagePath, editingCampaignId;
  String recurrence = 'none';
  int repeatDays = 30;
  bool shareTemplate = false, pushEnabledOnly = false;
  String filterLanguage = 'any';
  int activeDays = 0, joinedDays = 0, dailyLimit = 0;
  final excludedUsers = <String, Map<String, dynamic>>{};
  DateTime? scheduledAt;
  final selectedUsers = <String, Map<String, dynamic>>{};
  final translations = <String, List<TextEditingController>>{
    for (final code in ['ml', 'hi', 'ta', 'ar'])
      code: [TextEditingController(), TextEditingController()],
  };
  @override
  void initState() {
    super.initState();
    title.addListener(_refreshPreview);
    body.addListener(_refreshPreview);
    for (final pair in translations.values) {
      for (final controller in pair) {
        controller.addListener(_refreshPreview);
      }
    }
    selected = widget.initialRecipient == null
        ? null
        : Map.of(widget.initialRecipient!);
    if (selected != null) selectedUsers[selected!['id'] as String] = selected!;
  }

  void _refreshPreview() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final pair in translations.values) {
      for (final controller in pair) {
        controller.dispose();
      }
    }
    query.dispose();
    title.dispose();
    body.dispose();
    actionTarget.dispose();
    super.dispose();
  }

  Future<void> findUsers({int nextOffset = 0, bool newSearch = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
      if (newSearch) {
        search = query.text.trim();
        if (!advanced) selected = null;
      }
    });
    try {
      final result = await widget.gateway.search(search, nextOffset);
      if (mounted) {
        setState(() {
          users = result;
          offset = nextOffset;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Unable to find users.',
            'Users-നെ കണ്ടെത്താനായില്ല.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    if (advanced) {
      await sendAdvanced();
      return;
    }
    final heading = title.text.trim(), message = body.text.trim();
    if ((!inApp && !push) ||
        !widget.canEdit ||
        (!allUsers && selected == null) ||
        heading.isEmpty ||
        message.isEmpty ||
        RegExp(r'\[[^\]]+\]').hasMatch('$heading $message') ||
        heading.runes.length > 80 ||
        message.runes.length > 500) {
      setState(
        () => error = _t(
          context,
          'Choose a recipient, enter a title and message, and replace any [placeholders].',
          'Recipient തിരഞ്ഞെടുത്ത് title-ഉം message-ഉം നൽകുക.',
        ),
      );
      return;
    }
    Map<String, dynamic>? readiness;
    if (push) {
      setState(() => sending = true);
      try {
        readiness = await widget.gateway.pushReadiness(
          allUsers ? null : selected!['id'] as String,
        );
      } catch (_) {
        if (mounted) {
          setState(() => error = 'Could not check push registrations. Retry.');
        }
        return;
      } finally {
        if (mounted) setState(() => sending = false);
      }
      if (!mounted) return;
      if ((readiness['devices'] as num) == 0 && !inApp) {
        setState(
          () => error = 'No push-enabled devices for this audience. Ask users to sign in and enable Push notifications in Settings.',
        );
        return;
      }
    }
    final destination = allUsers
        ? _t(context, 'all active users', 'എല്ലാ active users')
        : (selected!['email'] as String? ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _t(context, 'Send notification?', 'Notification അയയ്ക്കണോ?'),
        ),
        content: Text(
          _t(context, 'Send to $destination?', '$destination-ന് അയയ്ക്കണോ?') +
              (readiness == null
                  ? ''
                  : '\nPush registered: ${readiness['users_with_devices']} users, ${readiness['devices']} devices. Other users will not receive push.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_t(context, 'Cancel', 'റദ്ദാക്കുക')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_t(context, 'Send', 'അയയ്ക്കുക')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || sending) return;
    final target = allUsers ? null : selected!['id'] as String;
    final payload = jsonEncode([target, heading, message, inApp, push]);
    if (lastPayload != payload) {
      lastPayload = payload;
      requestId = _requestId();
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final count = await widget.gateway.send(
        requestId!,
        target,
        heading,
        message,
        inApp: inApp,
        push: push,
      );
      if (!mounted) return;
      setState(() {
        title.clear();
        body.clear();
        requestId = null;
        lastPayload = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _t(
              context,
              'Queued for $count users.',
              '$count users-ന് അയയ്ക്കാൻ തയ്യാറാക്കി.',
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            push
                ? 'Could not confirm sending. Check that recipients enabled push, then retry without changing the message.'
                : 'Could not confirm sending. Retry without changing the message.',
            'അയച്ചത് സ്ഥിരീകരിക്കാനായില്ല. Message മാറ്റാതെ വീണ്ടും ശ്രമിക്കുക.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Map<String, dynamic> _campaignPayload({Map<String, dynamic>? testUser}) => {
    'channel': push ? 'push' : 'in_app',
    'audience': testUser == null ? audience : 'selected',
    'users': testUser == null ? selectedUsers.keys.toList() : [testUser['id']],
    'action': action,
    if (imagePath != null) 'image_path': imagePath,
    if (testUser == null && recurrence != 'none') 'recurrence': recurrence,
    if (testUser == null && recurrence != 'none' && scheduledAt != null)
      'repeat_until': scheduledAt!
          .toUtc()
          .add(Duration(days: repeatDays))
          .toIso8601String(),
    if ((action == 'tasks' || action == 'campaigns') &&
        actionTarget.text.trim().isNotEmpty)
      'action_target': actionTarget.text.trim(),
    if (widget.gateway is NotificationAudienceRulesGateway && testUser == null)
      'filters': {
        'language': filterLanguage,
        'push_enabled': pushEnabledOnly,
        'active_days': activeDays,
        'joined_days': joinedDays,
        'daily_limit': dailyLimit,
        'exclude': excludedUsers.keys.toList(),
      },
    'translations': {
      'en': {'title': title.text.trim(), 'body': body.text.trim()},
      for (final entry in translations.entries)
        if (entry.value.any((c) => c.text.trim().isNotEmpty))
          entry.key: {
            'title': entry.value[0].text.trim(),
            'body': entry.value[1].text.trim(),
          },
    },
  };

  Map<String, dynamic> _savedPayload(String kind) => {
    'campaign': _campaignPayload(),
    if (kind == 'template') 'shared': shareTemplate,
    if (kind == 'draft') 'selected_users': selectedUsers.values.toList(),
    if (kind == 'draft') 'excluded_users': excludedUsers.values.toList(),
    if (kind == 'draft') 'schedule': scheduledAt?.toIso8601String(),
    if (kind == 'draft') 'repeat_days': repeatDays,
  };

  void _restoreSaved(Map<String, dynamic> saved, String kind) {
    final data = Map<String, dynamic>.from(saved['campaign'] as Map);
    final content = Map<String, dynamic>.from(data['translations'] as Map);
    final english = Map<String, dynamic>.from(content['en'] as Map);
    setState(() {
      title.text = english['title'] as String? ?? '';
      body.text = english['body'] as String? ?? '';
      for (final entry in translations.entries) {
        final value = content[entry.key];
        final pair = value is Map ? value : {};
        entry.value[0].text = pair['title'] as String? ?? '';
        entry.value[1].text = pair['body'] as String? ?? '';
      }
      action = data['action'] as String? ?? '';
      actionTarget.text = data['action_target'] as String? ?? '';
      imagePath = data['image_path'] as String?;
      if (kind == 'template') shareTemplate = saved['shared'] == true;
      if (kind == 'draft') {
        audience = data['audience'] as String? ?? 'selected';
        recurrence = data['recurrence'] as String? ?? 'none';
        repeatDays = saved['repeat_days'] as int? ?? 30;
        final filters = data['filters'] is Map ? data['filters'] as Map : {};
        filterLanguage = filters['language'] as String? ?? 'any';
        pushEnabledOnly = filters['push_enabled'] == true;
        activeDays = filters['active_days'] as int? ?? 0;
        joinedDays = filters['joined_days'] as int? ?? 0;
        dailyLimit = filters['daily_limit'] as int? ?? 0;
        excludedUsers.clear();
        for (final raw in (saved['excluded_users'] as List? ?? [])) {
          final user = Map<String, dynamic>.from(raw as Map);
          excludedUsers[user['id'] as String] = user;
        }
        selectedUsers.clear();
        for (final raw in (saved['selected_users'] as List? ?? [])) {
          final user = Map<String, dynamic>.from(raw as Map);
          selectedUsers[user['id'] as String] = user;
        }
        selected = selectedUsers.values.firstOrNull;
        scheduledAt = DateTime.tryParse(saved['schedule'] as String? ?? '');
      }
      error = null;
    });
  }

  Future<void> sendAdvanced({Map<String, dynamic>? testUser}) async {
    if (testUser == null && editingCampaignId != null && scheduledAt == null) {
      setState(
        () => error = _t(
          context,
          'Choose a future schedule for the edited notification.',
          'പുതിയ schedule തിരഞ്ഞെടുക്കുക.',
        ),
      );
      return;
    }
    if (testUser == null && recurrence != 'none' && scheduledAt == null) {
      setState(
        () => error = _t(
          context,
          'Choose a schedule before setting a recurrence.',
          'ആദ്യം schedule തിരഞ്ഞെടുക്കുക.',
        ),
      );
      return;
    }
    final payload = _campaignPayload(testUser: testUser);
    final messages = payload['translations'] as Map<String, dynamic>;
    if (payload['action_target'] is String &&
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(payload['action_target'] as String)) {
      setState(
        () => error = _t(
          context,
          'Enter a valid campaign ID.',
          'ശരിയായ campaign ID നൽകുക.',
        ),
      );
      return;
    }
    if (!widget.canEdit ||
        (payload['audience'] == 'selected' &&
            (payload['users'] as List).isEmpty) ||
        messages.values.any((value) {
          final pair = value as Map;
          final heading = pair['title'] as String,
              message = pair['body'] as String;
          return heading.isEmpty ||
              message.isEmpty ||
              heading.runes.length > 80 ||
              message.runes.length > 500 ||
              RegExp(r'\[[^\]]+\]').hasMatch('$heading $message');
        })) {
      setState(
        () => error = _t(
          context,
          'Choose recipients and complete the title and message in each entered language. Replace any [placeholders].',
          'Recipients തിരഞ്ഞെടുത്ത് ഓരോ ഭാഷയിലും title, message എന്നിവ പൂരിപ്പിക്കുക.',
        ),
      );
      return;
    }
    final schedule = testUser == null ? scheduledAt : null;
    final identity = jsonEncode([
      payload,
      schedule?.toUtc().toIso8601String(),
      testUser == null ? editingCampaignId : null,
    ]);
    final retry = requestId != null && lastPayload == identity;
    if (!retry && schedule != null && !schedule.isAfter(DateTime.now())) {
      setState(
        () => error = _t(
          context,
          'Choose a future date and time.',
          'ഭാവിയിലെ തീയതിയും സമയവും തിരഞ്ഞെടുക്കുക.',
        ),
      );
      return;
    }
    var detail = _t(
      context,
      'Retry the same request. Check history if the result is uncertain.',
      'അതേ request വീണ്ടും ശ്രമിക്കുക.',
    );
    if (!retry) {
      setState(() {
        sending = true;
        error = null;
      });
      Map<String, dynamic> stats;
      try {
        stats = widget.gateway is NotificationAudienceRulesGateway
            ? await (widget.gateway as NotificationAudienceRulesGateway)
                  .audienceStatsWithRules(payload)
            : await advancedGateway.audienceStats(
                payload['audience'] as String,
                (payload['users'] as List).cast<String>(),
              );
      } catch (_) {
        if (mounted) {
          setState(() {
            sending = false;
            error = _t(
              context,
              'Could not check the audience. Try again.',
              'Recipients പരിശോധിക്കാനായില്ല. വീണ്ടും ശ്രമിക്കുക.',
            );
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => sending = false);
      if (push && schedule == null && (stats['devices'] as num? ?? 0) == 0) {
        setState(
          () => error = _t(
            context,
            'No push-enabled devices for this audience.',
            'ഈ audience-ൽ push enable ചെയ്ത devices ഇല്ല.',
          ),
        );
        return;
      }
      final audienceDescription = testUser != null
          ? testUser['email'].toString()
          : audience == 'selected'
          ? selectedUsers.values
                    .take(3)
                    .map((user) => user['email'].toString())
                    .join(', ') +
                (selectedUsers.length > 3
                    ? ' +${selectedUsers.length - 3}'
                    : '')
          : {
              'all': 'All eligible users',
              'active': 'Active in the last 30 days',
              'new': 'Joined in the last 30 days',
            }[audience]!;
      detail =
          '$audienceDescription\n${stats['users']} ${_t(context, 'eligible users', 'യോഗ്യരായ users')}${push ? '\n${stats['users_with_devices']} users · ${stats['devices']} ${_t(context, 'registered devices', 'registered devices')}' : ''}${schedule == null ? '' : '\n${_t(context, 'Scheduled for', 'Scheduled സമയം')}: ${schedule.toLocal()}\n${_t(context, 'Audience is evaluated at send time.', 'അയയ്ക്കുന്ന സമയത്താണ് audience പരിശോധിക്കുന്നത്.')}'}';
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          testUser != null
              ? _t(context, 'Send test?', 'Test അയയ്ക്കണോ?')
              : schedule == null
              ? _t(context, 'Send notification?', 'Notification അയയ്ക്കണോ?')
              : _t(context, 'Schedule notification?', 'Schedule ചെയ്യണോ?'),
        ),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_t(context, 'Cancel', 'റദ്ദാക്കുക')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              schedule == null
                  ? _t(context, 'Send', 'അയയ്ക്കുക')
                  : _t(context, 'Schedule', 'Schedule'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || sending) return;
    if (lastPayload != identity) {
      lastPayload = identity;
      requestId = _requestId();
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final result =
          editingCampaignId != null &&
              testUser == null &&
              schedule != null &&
              widget.gateway is NotificationAudienceRulesGateway
          ? await (widget.gateway as NotificationAudienceRulesGateway)
                .replaceScheduled(
                  editingCampaignId!,
                  requestId!,
                  payload,
                  schedule,
                )
          : await advancedGateway.submitCampaign(requestId!, payload, schedule);
      if (!mounted) return;
      setState(() {
        requestId = null;
        lastPayload = null;
        if (testUser == null) {
          title.clear();
          body.clear();
          for (final pair in translations.values) {
            for (final controller in pair) {
              controller.clear();
            }
          }
          scheduledAt = null;
          editingCampaignId = null;
          recurrence = 'none';
          imagePath = null;
          actionTarget.clear();
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['status'] == 'sent'
                ? _t(
                    context,
                    'Queued for ${result['recipients']} users.',
                    '${result['recipients']} users-ന് തയ്യാറാക്കി.',
                  )
                : result['status'] == 'scheduled'
                ? _t(
                    context,
                    'Notification scheduled.',
                    'Notification schedule ചെയ്തു.',
                  )
                : _t(
                    context,
                    'The scheduled notification was ${result['status']}. Check history.',
                    'Scheduled notification status history-ൽ പരിശോധിക്കുക.',
                  ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Could not confirm the request. Retry without changing it. Scheduling requires pg_cron.',
            'Request സ്ഥിരീകരിക്കാനായില്ല. മാറ്റാതെ വീണ്ടും ശ്രമിക്കുക.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> chooseNotificationImage() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'PNG or JPEG',
            extensions: ['png', 'jpg', 'jpeg'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > 524288) {
        throw const FormatException('Too large');
      }
      final bytes = await file.readAsBytes();
      final mime =
          bytes.length >= 8 &&
              bytes[0] == 137 &&
              bytes[1] == 80 &&
              bytes[2] == 78 &&
              bytes[3] == 71
          ? 'image/png'
          : bytes.length >= 3 &&
                bytes[0] == 255 &&
                bytes[1] == 216 &&
                bytes[2] == 255
          ? 'image/jpeg'
          : null;
      if (mime == null) throw const FormatException('Invalid image');
      await HomeSlide.parse({
        'id': 'preview',
        'kind': 'image',
        'title': 'Preview',
        'mime': mime,
        'image_base64': base64Encode(bytes),
      });
      if (!mounted) return;
      setState(() {
        sending = true;
        error = null;
      });
      final path = await (widget.gateway as NotificationMediaGateway)
          .uploadNotificationImage(bytes, mime);
      if (mounted) setState(() => imagePath = path);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Choose a valid PNG or JPEG up to 512 KB. Upload requires editor access.',
            '512 KB-ൽ താഴെയുള്ള PNG അല്ലെങ്കിൽ JPEG തിരഞ്ഞെടുക്കുക.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> chooseSchedule() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate:
          scheduledAt != null &&
              scheduledAt!.isAfter(now) &&
              scheduledAt!.isBefore(now.add(const Duration(days: 365)))
          ? scheduledAt!
          : now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(scheduledAt ?? now),
    );
    if (time != null && mounted) {
      setState(
        () => scheduledAt = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> chooseTestUser() async {
    final searchController = TextEditingController();
    var results = <Map<String, dynamic>>[];
    var busy = false;
    var failed = false;
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            _t(
              context,
              'Choose a test recipient',
              'Test recipient തിരഞ്ഞെടുക്കുക',
            ),
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: searchController,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Name, email or user ID',
                          counterText: '',
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: 'Search test recipient',
                      onPressed: busy
                          ? null
                          : () async {
                              setDialogState(() {
                                busy = true;
                                failed = false;
                              });
                              try {
                                final found = await widget.gateway.search(
                                  searchController.text.trim(),
                                  0,
                                );
                                if (dialogContext.mounted) {
                                  setDialogState(() => results = found);
                                }
                              } catch (_) {
                                if (dialogContext.mounted) {
                                  setDialogState(() => failed = true);
                                }
                              } finally {
                                if (dialogContext.mounted) {
                                  setDialogState(() => busy = false);
                                }
                              }
                            },
                    ),
                  ],
                ),
                if (busy) const LinearProgressIndicator(),
                if (failed)
                  Text(
                    _t(
                      context,
                      'Search failed. Try again.',
                      'തിരയൽ പരാജയപ്പെട്ടു. വീണ്ടും ശ്രമിക്കുക.',
                    ),
                  ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in results)
                        ListTile(
                          title: Text(
                            item['display_name']?.toString().isNotEmpty == true
                                ? item['display_name'].toString()
                                : item['email'].toString(),
                          ),
                          subtitle: Text(item['email'].toString()),
                          onTap: () => Navigator.pop(dialogContext, item),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_t(context, 'Cancel', 'റദ്ദാക്കുക')),
            ),
          ],
        ),
      ),
    );
    final user = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    searchController.dispose();
    if (user != null && mounted) await sendAdvanced(testUser: user);
  }

  Future<void> saveItem(String kind, {Map<String, dynamic>? existing}) async {
    final name = TextEditingController(
      text: existing?['name'] as String? ?? '',
    );
    final route = DialogRoute<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          existing == null
              ? _t(context, 'Save $kind', '$kind save ചെയ്യുക')
              : _t(context, 'Update $kind', '$kind update ചെയ്യുക'),
        ),
        content: TextField(
          controller: name,
          maxLength: 80,
          decoration: InputDecoration(labelText: _t(context, 'Name', 'പേര്')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t(context, 'Cancel', 'റദ്ദാക്കുക')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, name.text.trim()),
            child: Text(_t(context, 'Save', 'Save')),
          ),
        ],
      ),
    );
    final chosen = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    name.dispose();
    if (chosen == null || chosen.isEmpty || !mounted) return;
    try {
      await advancedGateway.saveItem(
        existing?['id'] as String?,
        kind,
        chosen,
        _savedPayload(kind),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t(context, 'Saved.', 'Save ചെയ്തു.'))),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Could not save. Try again.',
            'Save ചെയ്യാനായില്ല.',
          ),
        );
      }
    }
  }

  Future<void> showSaved(String kind) async {
    try {
      final allItems = await advancedGateway.savedItems(kind);
      final items = kind == 'draft'
          ? allItems
                .where(
                  (item) =>
                      ((item['payload'] as Map)['campaign']
                          as Map)['channel'] ==
                      (push ? 'push' : 'in_app'),
                )
                .toList()
          : allItems;
      if (!mounted) return;
      final choice = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            kind == 'draft'
                ? _t(context, 'Saved drafts', 'Saved drafts')
                : _t(context, 'Saved templates', 'Saved templates'),
          ),
          content: SizedBox(
            width: 520,
            child: items.isEmpty
                ? Text(_t(context, 'No saved items yet.', 'Saved items ഇല്ല.'))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in items)
                        ListTile(
                          title: Text(item['name'] as String),
                          subtitle: item['shared'] == true
                              ? Text(
                                  _t(
                                    context,
                                    'Shared template',
                                    'Shared template',
                                  ),
                                )
                              : null,
                          onTap: () => Navigator.pop(context, {
                            'operation': 'load',
                            'item': item,
                          }),
                          trailing: item['can_modify'] == false
                              ? null
                              : Wrap(
                                  children: [
                                    IconButton(
                                      tooltip: _t(
                                        context,
                                        'Replace with current',
                                        'നിലവിലെ message save ചെയ്യുക',
                                      ),
                                      onPressed: () => Navigator.pop(context, {
                                        'operation': 'replace',
                                        'item': item,
                                      }),
                                      icon: const Icon(Icons.save_outlined),
                                    ),
                                    IconButton(
                                      tooltip: _t(context, 'Delete', 'Delete'),
                                      onPressed: () => Navigator.pop(context, {
                                        'operation': 'delete',
                                        'item': item,
                                      }),
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                  ],
                                ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_t(context, 'Close', 'അടയ്ക്കുക')),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      final item = choice['item'] as Map<String, dynamic>;
      if (choice['operation'] == 'load') {
        _restoreSaved(Map<String, dynamic>.from(item['payload'] as Map), kind);
      }
      if (choice['operation'] == 'replace') {
        await saveItem(kind, existing: item);
      }
      if (choice['operation'] == 'delete') {
        await advancedGateway.deleteItem(item['id'] as String);
        if (mounted) await showSaved(kind);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Could not load saved items.',
            'Saved items ലഭ്യമല്ല.',
          ),
        );
      }
    }
  }

  Future<void> exportHistory(List<Map<String, dynamic>> items) async {
    try {
      final location = await getSaveLocation(
        suggestedName: 'notification-history.csv',
        acceptedTypeGroups: [
          const XTypeGroup(label: 'CSV', extensions: ['csv']),
        ],
      );
      if (location == null) return;
      await XFile.fromData(
        Uint8List.fromList(utf8.encode(notificationHistoryCsv(items))),
        mimeType: 'text/csv',
      ).saveTo(location.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _t(context, 'History exported.', 'History export ചെയ്തു.'),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Could not export history.',
            'History export ചെയ്യാനായില്ല.',
          ),
        );
      }
    }
  }

  Future<void> showHistory() async {
    try {
      final items = await advancedGateway.history();
      if (!mounted) return;
      var query = '', channel = 'all', status = 'all';
      final historyChoice = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) {
            final visible = items.where((item) {
              final payload = item['payload'] as Map;
              final message = (payload['translations'] as Map)['en'] as Map;
              final text =
                  '${message['title']} ${message['body']} ${item['scheduled_at']}'
                      .toLowerCase();
              return text.contains(query.toLowerCase()) &&
                  (channel == 'all' || payload['channel'] == channel) &&
                  (status == 'all' || item['status'] == status);
            }).toList();
            return AlertDialog(
              title: Text(
                _t(context, 'Notification history', 'Notification history'),
              ),
              content: SizedBox(
                width: 680,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t(
                        context,
                        'Latest 100 sends. Sent means provider acceptance; read and click counts start after this update.',
                        'കഴിഞ്ഞ 100 sends തിരയാം.',
                      ),
                    ),
                    TextField(
                      key: const Key('notification_history_search'),
                      decoration: InputDecoration(
                        labelText: _t(
                          context,
                          'Search messages',
                          'Messages തിരയുക',
                        ),
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (value) => setDialogState(() => query = value),
                    ),
                    Wrap(
                      spacing: 12,
                      children: [
                        DropdownButton<String>(
                          value: channel,
                          items: const [
                            DropdownMenuItem(
                              value: 'all',
                              child: Text('All channels'),
                            ),
                            DropdownMenuItem(
                              value: 'in_app',
                              child: Text('In-app'),
                            ),
                            DropdownMenuItem(
                              value: 'push',
                              child: Text('Push'),
                            ),
                            DropdownMenuItem(
                              value: 'both',
                              child: Text('Both'),
                            ),
                          ],
                          onChanged: (value) =>
                              setDialogState(() => channel = value!),
                        ),
                        DropdownButton<String>(
                          value: status,
                          items: const [
                            DropdownMenuItem(
                              value: 'all',
                              child: Text('All statuses'),
                            ),
                            DropdownMenuItem(
                              value: 'scheduled',
                              child: Text('Scheduled'),
                            ),
                            DropdownMenuItem(
                              value: 'sent',
                              child: Text('Sent'),
                            ),
                            DropdownMenuItem(
                              value: 'failed',
                              child: Text('Failed'),
                            ),
                            DropdownMenuItem(
                              value: 'cancelled',
                              child: Text('Cancelled'),
                            ),
                          ],
                          onChanged: (value) =>
                              setDialogState(() => status = value!),
                        ),
                        TextButton.icon(
                          onPressed: visible.isEmpty
                              ? null
                              : () => exportHistory(visible),
                          icon: const Icon(Icons.download),
                          label: Text(_t(context, 'Export CSV', 'CSV export')),
                        ),
                      ],
                    ),
                    Flexible(
                      child: visible.isEmpty
                          ? Text(
                              _t(
                                context,
                                items.isEmpty
                                    ? 'No campaign history yet.'
                                    : 'No matching notifications.',
                                'Notifications ഇല്ല.',
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: [
                                for (final item in visible)
                                  Builder(
                                    builder: (context) {
                                      final payload = item['payload'] as Map;
                                      final message =
                                          (payload['translations'] as Map)['en']
                                              as Map;
                                      final details =
                                          item['recipient_details'] as List? ??
                                          [];
                                      final names = <String, String>{
                                        for (final raw in details)
                                          (raw as Map)['id'].toString():
                                              raw['email']?.toString() ??
                                              raw['id'].toString(),
                                      };
                                      final users =
                                          (payload['users'] as List? ?? [])
                                              .map(
                                                (id) =>
                                                    names[id.toString()] ??
                                                    id.toString(),
                                              )
                                              .join(', ');
                                      return ListTile(
                                        title: Text(message['title'] as String),
                                        subtitle: Text(
                                          "${message['body']}\n${payload['channel']} · ${payload['audience']} · ${item['status']}\n${item['scheduled_at']}${users.isEmpty ? '' : '\nUsers: $users'}\nRecipients: ${item['recipient_count'] ?? '—'} · Queued: ${item['queued'] ?? '—'} · Sent: ${item['sent'] ?? '—'} · Failed: ${item['failed'] ?? '—'}\nRead: ${item['read_count'] ?? '—'} · Action clicks: ${item['click_count'] ?? '—'}",
                                        ),
                                        isThreeLine: true,
                                        trailing:
                                            item['status'] == 'scheduled' &&
                                                widget.canEdit
                                            ? Wrap(
                                                children: [
                                                  if (widget.gateway
                                                          is NotificationAudienceRulesGateway &&
                                                      payload['channel'] ==
                                                          (push
                                                              ? 'push'
                                                              : 'in_app'))
                                                    IconButton(
                                                      tooltip: 'Edit schedule',
                                                      icon: const Icon(
                                                        Icons.edit_outlined,
                                                      ),
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                            context,
                                                            {
                                                              'operation':
                                                                  'edit',
                                                              'item': item,
                                                            },
                                                          ),
                                                    ),
                                                  IconButton(
                                                    tooltip: _t(
                                                      context,
                                                      'Cancel schedule',
                                                      'Schedule റദ്ദാക്കുക',
                                                    ),
                                                    icon: const Icon(
                                                      Icons.cancel_outlined,
                                                    ),
                                                    onPressed: () =>
                                                        Navigator.pop(context, {
                                                          'operation': 'cancel',
                                                          'item': item,
                                                        }),
                                                  ),
                                                ],
                                              )
                                            : null,
                                      );
                                    },
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(_t(context, 'Close', 'അടയ്ക്കുക')),
                ),
              ],
            );
          },
        ),
      );
      if (historyChoice != null && mounted) {
        final item = historyChoice['item'] as Map<String, dynamic>;
        if (historyChoice['operation'] == 'cancel') {
          await advancedGateway.cancelCampaign(item['id'] as String);
          if (mounted) await showHistory();
        } else if (historyChoice['operation'] == 'edit') {
          final data = Map<String, dynamic>.from(item['payload'] as Map);
          final filters = data['filters'] is Map ? data['filters'] as Map : {};
          final excluded = (filters['exclude'] as List? ?? [])
              .map((id) => {'id': id, 'email': id})
              .toList();
          final at = DateTime.parse(item['scheduled_at'] as String).toLocal();
          final until = DateTime.tryParse(
            data['repeat_until'] as String? ?? '',
          );
          _restoreSaved({
            'campaign': data,
            'selected_users': item['recipient_details'] ?? [],
            'excluded_users': excluded,
            'schedule': at.toIso8601String(),
            'repeat_days':
                until == null ||
                    ![7, 30, 90].contains(until.difference(at).inDays)
                ? 30
                : until.difference(at).inDays,
          }, 'draft');
          setState(() {
            editingCampaignId = item['id'] as String;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = _t(
            context,
            'Could not load history.',
            'History ലഭ്യമല്ല.',
          ),
        );
      }
    }
  }

  static const _ink = Color(0xff201a45);
  static const _muted = Color(0xff77728d);
  static const _violet = Color(0xff5732d4);

  void _openChannel(AdminNotificationChannel channel) {
    if (channel == widget.channel || sending) return;
    if (widget.onChannelChanged != null) {
      widget.onChannelChanged!(channel);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          builder: (_) => AdminSendNotificationPage(
            gateway: widget.gateway,
            canEdit: widget.canEdit,
            initialRecipient: allUsers ? null : selected,
            channel: channel,
          ),
        ),
      );
    }
  }

  Widget _section({
    required String number,
    required String title,
    required String subtitle,
    required Widget child,
  }) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xffeae8f2)),
      boxShadow: [
        BoxShadow(
          color: _ink.withValues(alpha: .035),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xfff0edff),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                number,
                style: const TextStyle(
                  color: _violet,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: _ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        child,
      ],
    ),
  );

  Widget _channelButton(
    AdminNotificationChannel channel,
    String label,
    IconData icon,
  ) {
    final active = widget.channel == channel;
    return Expanded(
      child: InkWell(
        onTap: sending ? null : () => _openChannel(channel),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: _ink.withValues(alpha: .07),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: active ? _violet : _muted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: active ? _ink : _muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _audienceCard() => _section(
    number: '01',
    title: _t(context, 'Choose audience', 'സ്വീകർത്താക്കളെ തിരഞ്ഞെടുക്കുക'),
    subtitle: _t(
      context,
      'Select who should receive this message.',
      'ഈ സന്ദേശം ആർക്കാണ് ലഭിക്കേണ്ടതെന്ന് തിരഞ്ഞെടുക്കുക.',
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (advanced)
          DropdownButtonFormField<String>(
            key: ValueKey('notification_audience_$audience'),
            initialValue: audience,
            decoration: InputDecoration(
              labelText: _t(context, 'Audience', 'Audience'),
            ),
            items: [
              DropdownMenuItem(
                value: 'selected',
                child: Text(
                  _t(context, 'Selected users', 'തിരഞ്ഞെടുത്ത users'),
                ),
              ),
              DropdownMenuItem(
                value: 'all',
                child: Text(
                  _t(context, 'All eligible users', 'യോഗ്യരായ എല്ലാ users'),
                ),
              ),
              DropdownMenuItem(
                value: 'active',
                child: Text(
                  _t(
                    context,
                    'Active in the last 30 days',
                    'കഴിഞ്ഞ 30 ദിവസത്തിൽ active ആയ users',
                  ),
                ),
              ),
              DropdownMenuItem(
                value: 'new',
                child: Text(
                  _t(
                    context,
                    'Joined in the last 30 days',
                    'കഴിഞ്ഞ 30 ദിവസത്തിൽ ചേർന്ന users',
                  ),
                ),
              ),
            ],
            onChanged: sending || !widget.canEdit
                ? null
                : (value) => setState(() => audience = value!),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: const Color(0xfff8f7fc),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xffefedf5)),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                title: Text(
                  _t(context, 'All active users', 'എല്ലാ active users'),
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  _t(
                    context,
                    'Send to everyone eligible',
                    'യോഗ്യരായ എല്ലാവർക്കും അയയ്ക്കുക',
                  ),
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
                value: allUsers,
                onChanged: sending || !widget.canEdit
                    ? null
                    : (value) => setState(() {
                        allUsers = value;
                        selected = null;
                      }),
              ),
            ),
          ),
        if (widget.gateway is NotificationAudienceRulesGateway)
          _audienceRules(),
        if (advanced || !allUsers) ...[
          const SizedBox(height: 18),
          Text(
            _t(
              context,
              advanced && audience != 'selected'
                  ? 'FIND USERS TO EXCLUDE'
                  : advanced
                  ? 'FIND USERS (UP TO 100)'
                  : 'FIND A USER',
              'USER-നെ കണ്ടെത്തുക',
            ),
            style: const TextStyle(
              color: _muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('notification_user_search'),
                  controller: query,
                  maxLength: 100,
                  enabled: !sending && widget.canEdit,
                  onSubmitted: (_) => findUsers(newSearch: true),
                  decoration: InputDecoration(
                    hintText: _t(
                      context,
                      'Name, email or user ID',
                      'പേര്, email അല്ലെങ്കിൽ user ID',
                    ),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: _t(context, 'Search', 'തിരയുക'),
                onPressed: loading || sending || !widget.canEdit
                    ? null
                    : () => findUsers(newSearch: true),
                icon: const Icon(Icons.arrow_forward),
              ),
            ],
          ),
          if (advanced &&
              audience != 'selected' &&
              excludedUsers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final user in excludedUsers.values)
                  InputChip(
                    label: Text('Excluded: ${user['email']}'),
                    onDeleted: sending || !widget.canEdit
                        ? null
                        : () =>
                              setState(() => excludedUsers.remove(user['id'])),
                  ),
              ],
            ),
          ],
          if (advanced &&
              audience == 'selected' &&
              selectedUsers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final item in selectedUsers.values)
                  InputChip(
                    label: Text(
                      _t(
                        context,
                        'Selected: ${item['email'] ?? item['id']}',
                        'തിരഞ്ഞെടുത്തത്: ${item['email'] ?? item['id']}',
                      ),
                    ),
                    onDeleted: sending || !widget.canEdit
                        ? null
                        : () => setState(() {
                            selectedUsers.remove(item['id']);
                            selected = selectedUsers.values.firstOrNull;
                          }),
                  ),
              ],
            ),
          ],
          if (!advanced && selected != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xfff1edff),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: _violet, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _t(
                        context,
                        'Selected: ${selected!['email']}',
                        'തിരഞ്ഞെടുത്തത്: ${selected!['email']}',
                      ),
                      style: const TextStyle(color: _ink, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (loading) const LinearProgressIndicator(),
          for (final user in users)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                selected: advanced
                    ? (audience == 'selected' ? selectedUsers : excludedUsers)
                          .containsKey(user['id'])
                    : selected?['id'] == user['id'],
                leading: Icon(
                  (advanced
                          ? (audience == 'selected'
                                    ? selectedUsers
                                    : excludedUsers)
                                .containsKey(user['id'])
                          : selected?['id'] == user['id'])
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: _violet,
                ),
                onTap: sending || !widget.canEdit
                    ? null
                    : () => setState(() {
                        if (advanced) {
                          final id = user['id'] as String;
                          final selection = audience == 'selected'
                              ? selectedUsers
                              : excludedUsers;
                          if (selection.containsKey(id)) {
                            selection.remove(id);
                          } else if (selection.length < 100) {
                            selection[id] = user;
                          }
                          selected = selectedUsers.values.firstOrNull;
                        } else {
                          selected = user;
                        }
                      }),
                title: Text(
                  (user['display_name'] as String?)?.isNotEmpty == true
                      ? user['display_name'] as String
                      : user['email'] as String? ?? '',
                ),
                subtitle: Text(
                  '${user['email'] ?? ''} · ${user['public_id'] ?? ''}',
                ),
              ),
            ),
          if (users.isNotEmpty || offset > 0)
            Row(
              children: [
                TextButton(
                  onPressed: offset > 0 && !loading && !sending
                      ? () => findUsers(nextOffset: offset - 25)
                      : null,
                  child: Text(_t(context, 'Previous', 'മുമ്പത്തെ')),
                ),
                TextButton(
                  onPressed: users.length == 25 && !loading && !sending
                      ? () => findUsers(nextOffset: offset + 25)
                      : null,
                  child: Text(_t(context, 'Next', 'അടുത്തത്')),
                ),
              ],
            ),
        ],
      ],
    ),
  );

  Widget _audienceRules() => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        title: Text(
          _t(context, 'Advanced audience filters', 'Advanced audience filters'),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('language_filter_$filterLanguage'),
            initialValue: filterLanguage,
            decoration: const InputDecoration(labelText: 'User language'),
            items: const [
              DropdownMenuItem(value: 'any', child: Text('Any language')),
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'ml', child: Text('Malayalam')),
              DropdownMenuItem(value: 'hi', child: Text('Hindi')),
              DropdownMenuItem(value: 'ta', child: Text('Tamil')),
              DropdownMenuItem(value: 'ar', child: Text('Arabic')),
            ],
            onChanged: !widget.canEdit || sending
                ? null
                : (value) => setState(() => filterLanguage = value!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey('active_days_$activeDays'),
            initialValue: activeDays,
            decoration: const InputDecoration(labelText: 'Last sign-in'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Any time')),
              DropdownMenuItem(value: 7, child: Text('Last 7 days')),
              DropdownMenuItem(value: 30, child: Text('Last 30 days')),
              DropdownMenuItem(value: 90, child: Text('Last 90 days')),
            ],
            onChanged: !widget.canEdit || sending
                ? null
                : (v) => setState(() => activeDays = v!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey('joined_days_$joinedDays'),
            initialValue: joinedDays,
            decoration: const InputDecoration(labelText: 'Joined'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Any time')),
              DropdownMenuItem(value: 7, child: Text('Last 7 days')),
              DropdownMenuItem(value: 30, child: Text('Last 30 days')),
              DropdownMenuItem(value: 90, child: Text('Last 90 days')),
            ],
            onChanged: !widget.canEdit || sending
                ? null
                : (v) => setState(() => joinedDays = v!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey('daily_limit_$dailyLimit'),
            initialValue: dailyLimit,
            decoration: const InputDecoration(
              labelText: 'Maximum admin messages per user per UTC day',
            ),
            items: const [
              DropdownMenuItem(value: 0, child: Text('No limit')),
              DropdownMenuItem(value: 1, child: Text('1 per day')),
              DropdownMenuItem(value: 2, child: Text('2 per day')),
              DropdownMenuItem(value: 3, child: Text('3 per day')),
              DropdownMenuItem(value: 5, child: Text('5 per day')),
            ],
            onChanged: !widget.canEdit || sending
                ? null
                : (v) => setState(() => dailyLimit = v!),
          ),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              title: const Text('Only users with push-enabled devices'),
              value: pushEnabledOnly,
              onChanged: !widget.canEdit || sending
                  ? null
                  : (v) => setState(() => pushEnabledOnly = v),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _messageCard() => _section(
    number: '02',
    title: _t(context, 'Compose message', 'സന്ദേശം തയ്യാറാക്കുക'),
    subtitle: _t(
      context,
      'Use {{name}} to insert each user’s name.',
      'സ്വീകർത്താക്കൾക്കായി ഒരു സന്ദേശം എഴുതുക.',
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xfff7f5ff),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_outlined,
                    color: _violet,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _t(
                      context,
                      'Start with a template',
                      'Template തിരഞ്ഞെടുക്കുക',
                    ),
                    style: const TextStyle(
                      color: _ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<AdminMessageTemplate>(
                key: const Key('notification_template'),
                isExpanded: true,
                initialValue: messageTemplate,
                hint: Text(
                  _t(context, 'Choose a template', 'Template തിരഞ്ഞെടുക്കുക'),
                ),
                items: [
                  for (final template in adminMessageTemplates)
                    DropdownMenuItem(
                      value: template,
                      child: Text(template.name),
                    ),
                ],
                onChanged: !widget.canEdit || sending
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          messageTemplate = value;
                          title.text = value.title;
                          body.text = value.body;
                        });
                      },
              ),
              const SizedBox(height: 8),
              Text(
                _t(
                  context,
                  'Templates replace your text. Fill in any [placeholders] before sending.',
                  'Template ഉപയോഗിച്ച ശേഷം [placeholders] പൂരിപ്പിക്കുക.',
                ),
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          key: const Key('notification_title'),
          controller: title,
          enabled: widget.canEdit && !sending,
          maxLength: 80,
          decoration: InputDecoration(
            labelText: _t(context, 'Title', 'Title'),
            hintText: _t(
              context,
              'Give your message a title',
              'സന്ദേശത്തിന് ഒരു title നൽകുക',
            ),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          key: const Key('notification_body'),
          controller: body,
          enabled: widget.canEdit && !sending,
          maxLength: 500,
          minLines: 4,
          maxLines: 6,
          decoration: InputDecoration(
            labelText: _t(context, 'Message', 'Message'),
            hintText: _t(
              context,
              'Write your message here',
              'സന്ദേശം ഇവിടെ എഴുതുക',
            ),
            alignLabelWithHint: true,
          ),
        ),
        if (advanced) _advancedOptions(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            key: const Key('submit_notification'),
            onPressed: widget.canEdit && !sending ? send : null,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(
              push
                  ? _t(
                      context,
                      scheduledAt == null
                          ? 'Send push notification'
                          : 'Schedule push notification',
                      'Push notification അയയ്ക്കുക',
                    )
                  : _t(
                      context,
                      scheduledAt == null
                          ? 'Send in-app notification'
                          : 'Schedule in-app notification',
                      'In-app notification അയയ്ക്കുക',
                    ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: _violet,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        if (sending) const LinearProgressIndicator(),
      ],
    ),
  );

  Widget _advancedOptions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          title: Text(
            _t(context, 'Message in other languages', 'മറ്റു ഭാഷകളിലെ സന്ദേശം'),
          ),
          subtitle: Text(
            _t(
              context,
              'English is used when a translation is not supplied.',
              'Translation ഇല്ലെങ്കിൽ English ഉപയോഗിക്കും.',
            ),
          ),
          children: [
            for (final entry in {
              'ml': 'Malayalam',
              'hi': 'Hindi',
              'ta': 'Tamil',
              'ar': 'Arabic',
            }.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  entry.value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _ink,
                  ),
                ),
              ),
              TextField(
                key: Key('notification_${entry.key}_title'),
                controller: translations[entry.key]![0],
                enabled: widget.canEdit && !sending,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: _t(context, 'Title', 'Title'),
                ),
              ),
              TextField(
                key: Key('notification_${entry.key}_body'),
                controller: translations[entry.key]![1],
                enabled: widget.canEdit && !sending,
                maxLength: 500,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: _t(context, 'Message', 'Message'),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        key: ValueKey('notification_action_$action'),
        initialValue: action,
        decoration: InputDecoration(
          labelText: _t(context, 'Open in app', 'App-ൽ തുറക്കുക'),
        ),
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(_t(context, 'No action', 'Action ഇല്ല')),
          ),
          DropdownMenuItem(
            value: 'tasks',
            child: Text(_t(context, 'Tasks', 'Tasks')),
          ),
          DropdownMenuItem(
            value: 'campaigns',
            child: Text(_t(context, 'Campaigns', 'Campaigns')),
          ),
          DropdownMenuItem(
            value: 'wallet',
            child: Text(_t(context, 'Coin history', 'Coin history')),
          ),
          DropdownMenuItem(
            value: 'support',
            child: Text(_t(context, 'Support', 'Support')),
          ),
          DropdownMenuItem(
            value: 'updates',
            child: Text(_t(context, 'App updates', 'App updates')),
          ),
        ],
        onChanged: !widget.canEdit || sending
            ? null
            : (value) => setState(() => action = value!),
      ),
      if ((action == 'tasks' || action == 'campaigns') &&
          widget.gateway is NotificationMediaGateway) ...[
        const SizedBox(height: 12),
        TextField(
          controller: actionTarget,
          enabled: widget.canEdit && !sending,
          decoration: const InputDecoration(
            labelText: 'Specific campaign ID (optional)',
            helperText: 'Opens this task or your campaign when available.',
          ),
        ),
      ],
      if (widget.gateway is NotificationMediaGateway) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: !widget.canEdit || sending
                  ? null
                  : chooseNotificationImage,
              icon: const Icon(Icons.image_outlined),
              label: Text(imagePath == null ? 'Upload image' : 'Replace image'),
            ),
            if (imagePath != null)
              TextButton(
                onPressed: sending
                    ? null
                    : () => setState(() => imagePath = null),
                child: const Text('Remove image'),
              ),
          ],
        ),
        if (imagePath != null)
          const Text(
            'Image attached (public link).',
            style: TextStyle(color: _muted, fontSize: 11),
          ),
      ],
      if (widget.gateway is NotificationAudienceRulesGateway) ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('recurrence_$recurrence'),
          initialValue: recurrence,
          decoration: const InputDecoration(labelText: 'Repeat'),
          items: const [
            DropdownMenuItem(value: 'none', child: Text('One time')),
            DropdownMenuItem(value: 'daily', child: Text('Daily')),
            DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
          ],
          onChanged: !widget.canEdit || sending
              ? null
              : (v) => setState(() => recurrence = v!),
        ),
        if (recurrence != 'none')
          DropdownButtonFormField<int>(
            key: ValueKey('repeat_days_$repeatDays'),
            initialValue: repeatDays,
            decoration: const InputDecoration(labelText: 'Repeat for'),
            items: const [
              DropdownMenuItem(value: 7, child: Text('7 days')),
              DropdownMenuItem(value: 30, child: Text('30 days')),
              DropdownMenuItem(value: 90, child: Text('90 days')),
            ],
            onChanged: !widget.canEdit || sending
                ? null
                : (v) => setState(() => repeatDays = v!),
          ),
        if (recurrence != 'none')
          const Text(
            'Repeat times use a fixed UTC interval.',
            style: TextStyle(color: _muted, fontSize: 11),
          ),
      ],
      if (editingCampaignId != null)
        TextButton(
          onPressed: sending
              ? null
              : () => setState(() => editingCampaignId = null),
          child: const Text('Cancel editing'),
        ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: !widget.canEdit || sending ? null : chooseSchedule,
            icon: const Icon(Icons.schedule),
            label: Text(
              scheduledAt == null
                  ? _t(context, 'Schedule', 'Schedule')
                  : '${_t(context, 'Scheduled', 'Scheduled')}: ${MaterialLocalizations.of(context).formatShortDate(scheduledAt!)} ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(scheduledAt!))}',
            ),
          ),
          if (scheduledAt != null && editingCampaignId == null)
            TextButton(
              onPressed: sending
                  ? null
                  : () => setState(() => scheduledAt = null),
              child: Text(_t(context, 'Send now', 'ഇപ്പോൾ അയയ്ക്കുക')),
            ),
          OutlinedButton.icon(
            onPressed: !widget.canEdit || sending ? null : chooseTestUser,
            icon: const Icon(Icons.science_outlined),
            label: Text(_t(context, 'Send test', 'Test അയയ്ക്കുക')),
          ),
        ],
      ),
      Text(
        _t(
          context,
          'Schedule uses this computer’s local time. Audience is checked when sent.',
          'ഈ computer-ന്റെ local സമയമാണ് ഉപയോഗിക്കുന്നത്.',
        ),
        style: const TextStyle(color: _muted, fontSize: 11),
      ),
      const SizedBox(height: 12),
      Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          title: Text(
            _t(
              context,
              'Share saved template with other editors',
              'Template മറ്റു editors-മായി പങ്കിടുക',
            ),
          ),
          value: shareTemplate,
          onChanged: !widget.canEdit || sending
              ? null
              : (value) => setState(() => shareTemplate = value),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton(
            onPressed: !widget.canEdit || sending
                ? null
                : () => saveItem('draft'),
            child: Text(_t(context, 'Save draft', 'Draft save ചെയ്യുക')),
          ),
          OutlinedButton(
            onPressed: !widget.canEdit || sending
                ? null
                : () => showSaved('draft'),
            child: Text(_t(context, 'Open drafts', 'Drafts തുറക്കുക')),
          ),
          OutlinedButton(
            onPressed: !widget.canEdit || sending
                ? null
                : () => saveItem('template'),
            child: Text(_t(context, 'Save template', 'Template save ചെയ്യുക')),
          ),
          OutlinedButton(
            onPressed: !widget.canEdit || sending
                ? null
                : () => showSaved('template'),
            child: Text(_t(context, 'My templates', 'My templates')),
          ),
        ],
      ),
    ],
  );

  Widget _previewCard() => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: const Color(0xff27204d),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.visibility_outlined,
              color: Color(0xffc8baff),
              size: 18,
            ),
            const SizedBox(width: 8),
            Text(
              _t(context, 'LIVE PREVIEW', 'PREVIEW'),
              style: const TextStyle(
                color: Color(0xffc8baff),
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          push
              ? _t(context, 'On their device', 'Device-ൽ')
              : _t(context, 'Inside the app', 'App-ൽ'),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          _t(
            context,
            'Preview uses Alex as a sample name.',
            'നിങ്ങളുടെ സന്ദേശത്തിന്റെ preview.',
          ),
          style: const TextStyle(color: Color(0xffc4bddc), fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (advanced)
          DropdownButton<String>(
            value: previewLanguage,
            dropdownColor: const Color(0xff27204d),
            style: const TextStyle(color: Colors.white, fontSize: 12),
            items: const [
              DropdownMenuItem(value: 'en', child: Text('English')),
              DropdownMenuItem(value: 'ml', child: Text('Malayalam')),
              DropdownMenuItem(value: 'hi', child: Text('Hindi')),
              DropdownMenuItem(value: 'ta', child: Text('Tamil')),
              DropdownMenuItem(value: 'ar', child: Text('Arabic')),
            ],
            onChanged: (value) => setState(() => previewLanguage = value!),
          ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xffeeeaff),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  push
                      ? Icons.notifications_active_outlined
                      : Icons.inbox_outlined,
                  color: _violet,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'FREELAN SPACE',
                      style: TextStyle(
                        color: _muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .6,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      (previewLanguage == 'en' ||
                                      translations[previewLanguage]![0].text
                                          .trim()
                                          .isEmpty
                                  ? title.text
                                  : translations[previewLanguage]![0].text)
                              .trim()
                              .isEmpty
                          ? _t(
                              context,
                              'Your title goes here',
                              'Title ഇവിടെ കാണാം',
                            )
                          : (previewLanguage == 'en' ||
                                        translations[previewLanguage]![0].text
                                            .trim()
                                            .isEmpty
                                    ? title.text
                                    : translations[previewLanguage]![0].text)
                                .replaceAll('{{name}}', 'Alex'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      (previewLanguage == 'en' ||
                                      translations[previewLanguage]![1].text
                                          .trim()
                                          .isEmpty
                                  ? body.text
                                  : translations[previewLanguage]![1].text)
                              .trim()
                              .isEmpty
                          ? _t(
                              context,
                              'Your message will appear here.',
                              'Message ഇവിടെ കാണാം.',
                            )
                          : (previewLanguage == 'en' ||
                                        translations[previewLanguage]![1].text
                                            .trim()
                                            .isEmpty
                                    ? body.text
                                    : translations[previewLanguage]![1].text)
                                .replaceAll('{{name}}', 'Alex'),
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (imagePath != null &&
            widget.gateway is NotificationMediaGateway) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              (widget.gateway as NotificationMediaGateway).notificationImageUrl(
                imagePath!,
              ),
              height: 100,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, color: Color(0xffc8baff), size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                push
                    ? _t(
                        context,
                        'Push reaches registered devices with notifications enabled.',
                        'Push enable ചെയ്ത devices-ലാണ് notification ലഭിക്കുക.',
                      )
                    : _t(
                        context,
                        'This message appears in the user’s notification inbox.',
                        'ഈ സന്ദേശം user-ന്റെ notification inbox-ൽ കാണാം.',
                      ),
                style: const TextStyle(
                  color: Color(0xffd4cde7),
                  fontSize: 11,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AdminDestinationScaffold(
    destination: AdminDestination.notifications,
    appBar: AppBar(
      title: Text(
        push
            ? _t(context, 'Push notification', 'Push notification')
            : _t(context, 'In-app notification', 'In-app notification'),
      ),
    ),
    body: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 920;
        final form = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _audienceCard(),
            const SizedBox(height: 16),
            _messageCard(),
          ],
        );
        return ListView(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 40 : 20,
            vertical: 28,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t(
                        context,
                        'COMMUNICATIONS  /  SEND NOTIFICATION',
                        'COMMUNICATIONS  /  NOTIFICATION',
                      ),
                      style: const TextStyle(
                        color: _violet,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      push
                          ? _t(
                              context,
                              'Send a push notification',
                              'Push notification അയയ്ക്കുക',
                            )
                          : _t(
                              context,
                              'Send an in-app notification',
                              'In-app notification അയയ്ക്കുക',
                            ),
                      style: const TextStyle(
                        color: _ink,
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _t(
                        context,
                        'Reach the right people with a message that matters.',
                        'ശരിയായ ആളുകളിലേക്ക് സന്ദേശം എത്തിക്കുക.',
                      ),
                      style: const TextStyle(color: _muted, fontSize: 13),
                    ),
                    if (advanced) ...[
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: showHistory,
                        icon: const Icon(Icons.history),
                        label: Text(
                          _t(
                            context,
                            'Notification history & delivery',
                            'Notification history & delivery',
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 480),
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: const Color(0xffeae8f3),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          _channelButton(
                            AdminNotificationChannel.inApp,
                            _t(context, 'In-app', 'In-app'),
                            Icons.inbox_outlined,
                          ),
                          _channelButton(
                            AdminNotificationChannel.push,
                            _t(context, 'Push', 'Push'),
                            Icons.notifications_active_outlined,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: form),
                          const SizedBox(width: 20),
                          Expanded(flex: 2, child: _previewCard()),
                        ],
                      )
                    else ...[
                      form,
                      const SizedBox(height: 16),
                      _previewCard(),
                    ],
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
