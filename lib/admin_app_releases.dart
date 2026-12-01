import 'admin_destination.dart';

import 'dart:io';

import 'admin_release_audience.dart';
import 'admin_release_activity.dart';
import 'admin_release_console.dart';
import 'admin_notifications.dart';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_operations.dart';
import 'admin_design.dart';
import 'app_updates.dart';
import 'admin_referral_download.dart';
import 'referral_download.dart';

enum _ReleasePage { referral, publish, history, dashboard, audit }

class AdminAppReleasesPage extends StatefulWidget {
  const AdminAppReleasesPage({
    super.key,
    required this.client,
    required this.canEdit,
  });
  final SupabaseClient client;
  final bool canEdit;
  @override
  State<AdminAppReleasesPage> createState() => _AdminAppReleasesPageState();
}

class _AdminAppReleasesPageState extends State<AdminAppReleasesPage> {
  final code = TextEditingController(),
      name = TextEditingController(),
      notes = TextEditingController();
  XFile? apk;
  Map<String, dynamic>? recipient;
  bool busy = false;
  _ReleasePage page = _ReleasePage.referral;
  int referralRevision = 0;
  String? error, stagedKey, stagedHash, verifiedName;
  int? stagedSize, verifiedCode;
  double? uploadProgress;
  String stage = 'Ready to verify';
  String? failedCheck;
  final search = TextEditingController();
  String audienceFilter = 'all';
  DateTime? fromDate, toDate;
  int historyOffset = 0;
  late Future<List<Map<String, dynamic>>> dashboard, audit;
  late Future<List<Map<String, dynamic>>> releases;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    releases = widget.client
        .rpc(
          'admin_release_history_search',
          params: {
            'p_query': search.text.trim(),
            'p_audience': audienceFilter,
            'p_from': fromDate?.toIso8601String().substring(0, 10),
            'p_to': toDate?.toIso8601String().substring(0, 10),
            'p_offset': historyOffset,
          },
        )
        .then((rows) => List<Map<String, dynamic>>.from(rows as List));
    dashboard = widget.client
        .rpc('admin_release_dashboard')
        .then((rows) => List<Map<String, dynamic>>.from(rows as List));
    audit = widget.client
        .rpc('admin_release_audit')
        .then((rows) => List<Map<String, dynamic>>.from(rows as List));
  }

  @override
  void dispose() {
    code.dispose();
    name.dispose();
    notes.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Android APK', extensions: ['apk']),
        ],
      );
      if (file == null) return;
      if (!mounted) return;
      setState(() {
        apk = null;
        stagedKey = null;
        failedCheck = null;
        stage = 'Ready to verify';
        uploadProgress = null;
        error = null;
      });
      if (await file.length() > maxApkBytes) {
        if (mounted) setState(() => error = 'APK must be at most 200 MiB.');
        return;
      }
      if (mounted) {
        setState(() {
          apk = file;
          stagedKey = null;
          stage = 'Ready to verify';
          uploadProgress = null;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Unable to read the APK. Choose the file again.',
        );
      }
    }
  }

  bool validBuild() {
    final version = int.tryParse(code.text.trim());
    if (version == null ||
        version < 1 ||
        version > 2100000000 ||
        name.text.trim().isEmpty ||
        name.text.trim().length > 60 ||
        notes.text.trim().length > 4000 ||
        apk == null) {
      setState(
        () => error = 'Choose a signed APK and enter its version code, version name and release notes.',
      );
      return false;
    }
    if (recipient != null && recipient!['id'] == null) {
      setState(() => error = 'Select a release recipient.');
      return false;
    }
    return true;
  }

  bool get verified =>
      stagedKey != null &&
      verifiedCode == int.tryParse(code.text.trim()) &&
      verifiedName == name.text.trim();

  Future<void> verifyApk() async {
    if (!validBuild()) return;
    setState(() {
      busy = true;
      error = null;
      stagedKey = null;
      failedCheck = null;
      stage = 'Preparing secure upload';
      uploadProgress = null;
    });
    try {
      if (!await verifyAdminMfa(context, widget.client)) {
        if (mounted) setState(() => stage = 'Ready to verify');
        return;
      }
      final file = apk!;
      final version = int.parse(code.text.trim());
      final versionName = name.text.trim();
      final bytes = await file.readAsBytes();
      if (bytes.length < 4 ||
          bytes.length > maxApkBytes ||
          bytes[0] != 0x50 ||
          bytes[1] != 0x4b) {
        throw const FormatException('Invalid APK');
      }
      final hash = sha256.convert(bytes).toString();
      final prepared = await widget.client.functions.invoke(
        'app-release-upload',
        body: {'action': 'prepare', 'size': bytes.length},
      );
      final upload = prepared.data as Map<String, dynamic>;
      final uri = Uri.parse(upload['url'] as String);
      if (uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
        throw const FormatException('Invalid upload URL');
      }
      final http = HttpClient();
      try {
        final request = await http.putUrl(uri);
        request.followRedirects = false;
        request.contentLength = bytes.length;
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/vnd.android.package-archive',
        );
        request.headers.set(HttpHeaders.ifNoneMatchHeader, '*');
        if (mounted) {
          setState(() {
            stage = 'Sending APK';
            uploadProgress = 0;
          });
        }
        const chunkSize = 256 * 1024;
        for (var offset = 0; offset < bytes.length; offset += chunkSize) {
          final end = (offset + chunkSize).clamp(0, bytes.length);
          request.add(bytes.sublist(offset, end));
          await request.flush();
          if (mounted) setState(() => uploadProgress = end / bytes.length);
        }
        final response = await request.close();
        await response.drain<void>();
        if (response.statusCode != 200) {
          throw const FormatException('Upload failed');
        }
      } finally {
        http.close(force: true);
      }
      if (mounted) {
        setState(() {
          stage = 'Verifying signature, package, version and hash';
          uploadProgress = null;
        });
      }
      final verification = await widget.client.functions.invoke(
        'app-release-upload',
        body: {
          'action': 'verify',
          'key': upload['key'],
          'size': bytes.length,
          'sha256': hash,
          'versionCode': version,
          'versionName': versionName,
          'notes': notes.text.trim(),
        },
      );
      final result = verification.data as Map<String, dynamic>;
      if (result['verified'] != true) {
        if (mounted) {
          setState(() {
            failedCheck = result['failedCheck'] as String?;
            stage = 'Verification failed';
            error =
                'The ${failedCheck ?? 'APK'} check failed. Correct the APK or build details and verify again.';
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          stagedKey = upload['key'] as String;
          stagedHash = hash;
          stagedSize = bytes.length;
          verifiedCode = version;
          verifiedName = versionName;
          stage = 'Verification passed';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          stage = 'Verification not confirmed';
          uploadProgress = null;
          error = 'Upload or verification failed. Check the APK, build details, validator configuration and connection, then verify again.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> publish() async {
    if (!validBuild()) return;
    if (!verified) {
      setState(
        () => error = 'Verify the APK and build details before publishing.',
      );
      return;
    }
    final version = verifiedCode!;
    final versionName = verifiedName!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Publish app update?'),
        content: Text(
          'Version $versionName (build $version) will be offered to ${recipient == null ? 'all active users' : recipient!['email']}. The APK will be verified again before publication.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      stage = 'Rechecking and publishing';
      uploadProgress = null;
    });
    try {
      if (!await verifyAdminMfa(context, widget.client)) {
        if (mounted) setState(() => stage = 'Verification passed');
        return;
      }
      await widget.client.functions.invoke(
        'app-release-upload',
        body: {
          'action': 'publish',
          'key': stagedKey,
          'size': stagedSize,
          'sha256': stagedHash,
          'versionCode': version,
          'versionName': versionName,
          'notes': notes.text.trim(),
          'targetUser': recipient?['id'],
        },
      );
      if (mounted) {
        setState(() {
          apk = null;
          stagedKey = null;
          code.clear();
          name.clear();
          notes.clear();
          stage = 'Published';
          load();
          referralRevision++;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          stage = 'Publication unconfirmed';
          error = 'Unable to confirm publication. Refresh release history before retrying; the release may already be published.';
          load();
          referralRevision++;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> promote(String releaseId) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!await verifyAdminMfa(context, widget.client)) return;
      await widget.client.rpc(
        'admin_promote_app_release',
        params: {'p_release': releaseId},
      );
      if (mounted) {
        setState(() {
          load();
          referralRevision++;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Update published to all active users.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'Unable to confirm publication. Refresh releases before retrying. A newer release may already be available to everyone.';
          load();
          referralRevision++;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget releaseForm(bool wide) {
    final codeField = TextField(
      controller: code,
      enabled: !busy,
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        labelText: 'APK version code (build number)',
      ),
    );
    final nameField = TextField(
      controller: name,
      enabled: !busy,
      maxLength: 60,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(labelText: 'Version name'),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Upload new release',
              style: TextStyle(
                color: adminText,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add the build details and choose who receives this update.',
            ),
            const SizedBox(height: 24),
            const _FormLabel('01', 'Build details'),
            const SizedBox(height: 14),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: codeField),
                  const SizedBox(width: 16),
                  Expanded(child: nameField),
                ],
              )
            else ...[
              codeField,
              const SizedBox(height: 16),
              nameField,
            ],
            const SizedBox(height: 8),
            TextField(
              controller: notes,
              enabled: !busy,
              maxLength: 4000,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'What is new?'),
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 16),
            const _FormLabel('02', 'Release audience'),
            const SizedBox(height: 8),
            AdminReleaseAudience(
              gateway: SupabaseAdminNotificationGateway(widget.client),
              enabled: !busy,
              onChanged: (value) => setState(() => recipient = value),
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 16),
            const _FormLabel('03', 'Signed APK'),
            const SizedBox(height: 8),
            const Text('Choose a signed universal APK, up to 200 MiB.'),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: busy ? null : pick,
              icon: const Icon(Icons.upload_file_outlined),
              label: Text(apk?.name ?? 'Choose signed APK'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : verifyApk,
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Upload and verify APK'),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xfff5f1ff),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    verified ? 'Verification passed' : stage,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    verified
                        ? 'Signature, package, version and SHA-256 verified by server.'
                        : 'Server checks signature, package, version and SHA-256 before publication.',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final check in [
                        'signature',
                        'package',
                        'version',
                        'hash',
                      ])
                        Chip(
                          avatar: Icon(
                            verified
                                ? Icons.check_circle
                                : failedCheck == check
                                ? Icons.error_outline
                                : Icons.schedule,
                            size: 16,
                          ),
                          label: Text(
                            '${check.toUpperCase()} · ${verified
                                ? 'Passed'
                                : failedCheck == check
                                ? 'Failed'
                                : 'Pending'}',
                          ),
                        ),
                    ],
                  ),
                  if (busy) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: uploadProgress),
                    if (uploadProgress != null)
                      Text('${(uploadProgress! * 100).round()}% sent'),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : publish,
              icon: const Icon(Icons.publish),
              label: Text(busy ? 'Uploading & publishing…' : 'Publish update'),
            ),
          ],
        ),
      ),
    );
  }

  Widget pageIntro({
    required String eyebrow,
    required String title,
    required String description,
    required IconData icon,
  }) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xffeee7ff), Color(0xfffaf8ff)],
      ),
      border: Border.all(color: const Color(0xffded1fa)),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(icon, color: adminAccent, size: 26),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: const TextStyle(
                  color: adminAccent,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: const TextStyle(
                  color: adminText,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                style: const TextStyle(color: Color(0xff5c507b), height: 1.5),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget sectionNav(
    _ReleasePage value,
    IconData icon,
    String title,
    String detail,
  ) {
    final selected = page == value;
    return Material(
      color: selected ? adminAccent : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('release_nav_${value.name}'),
        onTap: () => setState(() => page = value),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? adminAccent : const Color(0xffe1d8f2),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: .16)
                      : const Color(0xfff0eaff),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: selected ? Colors.white : adminAccent,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: selected ? Colors.white : adminText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: TextStyle(
                        color: selected
                            ? const Color(0xffe1d5ff)
                            : const Color(0xff74698c),
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget history() => FutureBuilder<List<Map<String, dynamic>>>(
    future: releases,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Card(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Unable to load releases. Check migration and access.'),
          ),
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      if (snapshot.data!.isEmpty && historyOffset > 0) {
        return TextButton(
          onPressed: () => setState(() {
            historyOffset = (historyOffset - 20).clamp(0, 100000);
            load();
          }),
          child: const Text('No more releases · Previous page'),
        );
      }
      if (snapshot.data!.isEmpty) {
        return const Card(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(
              children: [
                Icon(Icons.inventory_2_outlined, size: 38, color: adminAccent),
                SizedBox(height: 12),
                Text(
                  'No releases published yet.',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: adminText,
                  ),
                ),
                SizedBox(height: 4),
                Text('Published updates will appear here.'),
              ],
            ),
          ),
        );
      }
      return Column(
        children: [
          for (final row in snapshot.data!)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xffeee8ff),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.android, color: adminAccent),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${row['version_name']} · build ${row['version_code']}',
                                style: const TextStyle(
                                  color: adminText,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                row['target_user_id'] == null
                                    ? 'All active users'
                                    : 'Specific user · ${row['target_user_id']}',
                                style: const TextStyle(
                                  color: Color(0xff665780),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if ('${row['notes'] ?? ''}'.isNotEmpty) ...[
                      Text('${row['notes']}'),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      'Published · ${row['created_at']}',
                      style: const TextStyle(
                        color: Color(0xff74698c),
                        fontSize: 12,
                      ),
                    ),
                    if (widget.canEdit && row['target_user_id'] != null)
                      AdminReleasePromoteButton(
                        versionName: row['version_name'] as String,
                        versionCode: row['version_code'] as int,
                        enabled: !busy,
                        onConfirm: () => promote(row['id'] as String),
                      ),
                    if (widget.canEdit && row['target_user_id'] != null)
                      AddReleaseRecipient(
                        client: widget.client,
                        releaseId: row['id'] as String,
                        enabled: !busy,
                        onAdded: () => setState(load),
                      ),
                    const Divider(height: 28),
                    AdminReleaseActivity(
                      client: widget.client,
                      releaseId: row['id'] as String,
                    ),
                  ],
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: historyOffset == 0
                    ? null
                    : () => setState(() {
                        historyOffset -= 20;
                        load();
                      }),
                child: const Text('Previous releases'),
              ),
              Text('Page ${historyOffset ~/ 20 + 1}'),
              TextButton(
                onPressed: snapshot.data!.length < 20
                    ? null
                    : () => setState(() {
                        historyOffset += 20;
                        load();
                      }),
                child: const Text('Next releases'),
              ),
            ],
          ),
        ],
      );
    },
  );

  Widget historyFilters() => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 240,
            child: TextField(
              controller: search,
              decoration: const InputDecoration(
                labelText: 'Version or build',
                prefixIcon: Icon(Icons.search),
              ),
              onSubmitted: (_) => setState(() {
                historyOffset = 0;
                load();
              }),
            ),
          ),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: audienceFilter,
              decoration: const InputDecoration(labelText: 'Audience'),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All audiences')),
                DropdownMenuItem(value: 'global', child: Text('All users')),
                DropdownMenuItem(
                  value: 'targeted',
                  child: Text('Selected users'),
                ),
              ],
              onChanged: (v) => setState(() {
                audienceFilter = v!;
                historyOffset = 0;
                load();
              }),
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            label: Text(
              fromDate == null
                  ? 'From date'
                  : fromDate!.toIso8601String().substring(0, 10),
            ),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: fromDate ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d != null && mounted) {
                setState(() {
                  fromDate = d;
                  historyOffset = 0;
                  load();
                });
              }
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            label: Text(
              toDate == null
                  ? 'To date'
                  : toDate!.toIso8601String().substring(0, 10),
            ),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: toDate ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2100),
              );
              if (d != null && mounted) {
                setState(() {
                  toDate = d;
                  historyOffset = 0;
                  load();
                });
              }
            },
          ),
          FilledButton.tonal(
            onPressed: () => setState(() {
              historyOffset = 0;
              load();
            }),
            child: const Text('Search'),
          ),
          TextButton(
            onPressed: () => setState(() {
              search.clear();
              fromDate = null;
              toDate = null;
              audienceFilter = 'all';
              historyOffset = 0;
              load();
            }),
            child: const Text('Reset'),
          ),
        ],
      ),
    ),
  );

  Widget pageContent(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AdminDestinationScaffold(
    destination: AdminDestination.releases,
    appBar: AdminPageBar(
      title: 'App releases',
      icon: Icons.rocket_launch,
      desktop: adminWideHeader(context),
      subtitle: 'Manage app updates and release history.',
      actions: [
        IconButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  load();
                  referralRevision++;
                }),
          tooltip: 'Refresh releases',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final items = [
                    sectionNav(
                      _ReleasePage.referral,
                      Icons.link_rounded,
                      'Referral link',
                      'Manage download URL',
                    ),
                    sectionNav(
                      _ReleasePage.publish,
                      Icons.cloud_upload_outlined,
                      'Publish app',
                      'Create an update',
                    ),
                    sectionNav(
                      _ReleasePage.history,
                      Icons.history_rounded,
                      'Release history',
                      'Review published builds',
                    ),
                    sectionNav(
                      _ReleasePage.dashboard,
                      Icons.insights_outlined,
                      'Dashboard',
                      'Release overview',
                    ),
                    sectionNav(
                      _ReleasePage.audit,
                      Icons.manage_search,
                      'Audit log',
                      'Release activity',
                    ),
                  ];
                  if (constraints.maxWidth < 1200) {
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final item in items)
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: SizedBox(width: 210, child: item),
                            ),
                        ],
                      ),
                    );
                  }
                  return Row(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(child: items[i]),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: page.index,
            children: [
              pageContent([
                pageIntro(
                  eyebrow: '01 / REFERRAL',
                  title: 'Make sharing effortless',
                  description: 'Manage the app download link people share alongside their referral code.',
                  icon: Icons.link_rounded,
                ),
                const SizedBox(height: 20),
                AdminReferralDownloadCard(
                  key: ValueKey(referralRevision),
                  gateway: ReferralDownloadGateway(widget.client),
                  canEdit: widget.canEdit,
                  lastChanged: audit,
                  onChanged: () => setState(load),
                ),
              ]),
              pageContent([
                pageIntro(
                  eyebrow: '02 / PUBLISH',
                  title: 'Distribute Android updates',
                  description: 'Upload a signed universal APK with a higher version code. Users receive an update notification and confirm installation in Android.',
                  icon: Icons.cloud_upload_outlined,
                ),
                const SizedBox(height: 20),
                if (widget.canEdit)
                  LayoutBuilder(
                    builder: (context, constraints) =>
                        releaseForm(constraints.maxWidth >= 700),
                  )
                else
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'You have view-only access. An editor can publish app updates.',
                      ),
                    ),
                  ),
                if (error != null && page == _ReleasePage.publish)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ]),
              pageContent([
                pageIntro(
                  eyebrow: '03 / HISTORY',
                  title: 'Published releases',
                  description: 'Review previous builds, their audiences and installation reports.',
                  icon: Icons.history_rounded,
                ),
                const SizedBox(height: 20),
                if (error != null && page == _ReleasePage.history)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                historyFilters(),
                const SizedBox(height: 12),
                history(),
              ]),
              pageContent([
                pageIntro(
                  eyebrow: '04 / OVERVIEW',
                  title: 'Release dashboard',
                  description: 'Track the latest published build and its reported adoption.',
                  icon: Icons.insights_outlined,
                ),
                const SizedBox(height: 20),
                ReleaseDashboard(future: dashboard),
              ]),
              pageContent([
                pageIntro(
                  eyebrow: '05 / AUDIT',
                  title: 'Release activity',
                  description:
                      'Review publication, rollout and referral link changes.',
                  icon: Icons.manage_search,
                ),
                const SizedBox(height: 20),
                ReleaseAudit(future: audit),
              ]),
            ],
          ),
        ),
      ],
    ),
  );
}

class AdminReleasePromoteButton extends StatelessWidget {
  const AdminReleasePromoteButton({
    super.key,
    required this.versionName,
    required this.versionCode,
    required this.enabled,
    required this.onConfirm,
  });
  final String versionName;
  final int versionCode;
  final bool enabled;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: !enabled
        ? null
        : () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('Publish to all users?'),
                content: Text(
                  'Version $versionName (build $versionCode) will be offered to all active users using the same APK.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Publish to all'),
                  ),
                ],
              ),
            );
            if (confirmed == true && context.mounted) onConfirm();
          },
    icon: const Icon(Icons.public),
    label: const Text('Publish to all users'),
  );
}

class _FormLabel extends StatelessWidget {
  const _FormLabel(this.number, this.title);
  final String number, title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xffeee8ff),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          number,
          style: const TextStyle(
            color: adminAccent,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Text(
        title,
        style: const TextStyle(
          color: adminText,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    ],
  );
}
