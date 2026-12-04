import 'dart:math';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'evidence_image.dart';
import 'real_name_verification.dart' show verificationText;

const _bucket = 'instagram-report-proof';
const _imageLimit = 5 * 1024 * 1024;
const _videoLimit = 20 * 1024 * 1024;

String _newReportId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

Future<List<Map>> _load(SupabaseClient client, String method) async =>
    (await client.rpc(method) as List).cast<Map>();

class InstagramUsernameReportsPage extends StatefulWidget {
  const InstagramUsernameReportsPage({
    super.key,
    required this.client,
    this.username = '',
  });

  final SupabaseClient client;
  final String username;

  @override
  State<InstagramUsernameReportsPage> createState() =>
      _InstagramUsernameReportsPageState();
}

class _InstagramUsernameReportsPageState
    extends State<InstagramUsernameReportsPage> {
  late final username = TextEditingController(text: widget.username);
  late final owner = widget.client.auth.currentUser?.id;
  late var reports = _load(widget.client, 'my_instagram_username_reports');
  XFile? screenshot, recording;
  bool busy = false, picking = false;
  String? message;

  String t(String en, String ml) => verificationText(context, en, ml);

  @override
  void dispose() {
    username.dispose();
    super.dispose();
  }

  Future<void> pick(bool video) async {
    setState(() => picking = true);
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          video
              ? const XTypeGroup(
                  label: 'MP4 video',
                  extensions: ['mp4'],
                  mimeTypes: ['video/mp4'],
                  uniformTypeIdentifiers: ['public.mpeg-4'],
                )
              : const XTypeGroup(
                  label: 'Screenshot',
                  extensions: ['png', 'jpg', 'jpeg'],
                  mimeTypes: ['image/png', 'image/jpeg'],
                  uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
                ),
        ],
      );
      if (file == null || !mounted) return;
      final size = await file.length();
      if (!mounted) return;
      setState(() {
        if (size <= 0 || size > (video ? _videoLimit : _imageLimit)) {
          message = t(
            'Choose a screenshot up to 5 MB and an MP4 up to 20 MB.',
            '5 MB വരെയുള്ള screenshot-ഉം 20 MB വരെയുള്ള MP4-ഉം തിരഞ്ഞെടുക്കുക.',
          );
          return;
        }
        message = null;
        if (video) {
          recording = file;
        } else {
          screenshot = file;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => message = t('Could not open the file.', 'ഫയൽ തുറക്കാനായില്ല.'),
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> submit() async {
    final handle = username.text.trim().replaceFirst(RegExp(r'^@'), '');
    if (!RegExp(r'^[A-Za-z0-9._]{1,30}$').hasMatch(handle)) {
      setState(
        () => message = t(
          'Enter a valid Instagram username.',
          'ശരിയായ Instagram username നൽകുക.',
        ),
      );
      return;
    }
    final image = screenshot;
    final video = recording;
    if (image == null || video == null) return;
    final client = widget.client;
    final storage = client.storage.from(_bucket);
    final uploaded = <String>[];
    void ensureSession() {
      if (!mounted || owner == null || owner != client.auth.currentUser?.id) {
        throw const AuthException('Session ended.');
      }
    }

    setState(() {
      busy = true;
      message = null;
    });
    try {
      ensureSession();
      final id = _newReportId();
      final prefix = '$owner/$id';
      final imageBytes = await image.readAsBytes();
      final videoBytes = await video.readAsBytes();
      if (imageBytes.length > _imageLimit ||
          videoBytes.length > _videoLimit ||
          videoBytes.length < 12 ||
          String.fromCharCodes(videoBytes.sublist(4, 8)) != 'ftyp') {
        throw const FormatException(
          'Choose a PNG or JPEG screenshot and an MP4 screen recording within the size limits.',
        );
      }
      await validateEvidenceImage(imageBytes, maxBytes: _imageLimit);
      final mime = imageBytes.first == 137 ? 'image/png' : 'image/jpeg';
      ensureSession();
      final imagePath =
          '$prefix/screenshot.${mime == 'image/png' ? 'png' : 'jpg'}';
      uploaded.add(imagePath);
      await storage.uploadBinary(
        imagePath,
        imageBytes,
        fileOptions: FileOptions(contentType: mime),
      );
      ensureSession();
      final videoPath = '$prefix/recording.mp4';
      uploaded.add(videoPath);
      await storage.uploadBinary(
        videoPath,
        videoBytes,
        fileOptions: const FileOptions(contentType: 'video/mp4'),
      );
      ensureSession();
      await client.rpc(
        'submit_instagram_username_report',
        params: {'p_id': id, 'p_username': handle},
      );
      ensureSession();
      setState(() {
        screenshot = null;
        recording = null;
        username.clear();
        reports = _load(client, 'my_instagram_username_reports');
        message = t(
          'Report sent for review.',
          'റിപ്പോർട്ട് പരിശോധനയ്ക്ക് അയച്ചു.',
        );
      });
    } catch (error) {
      if (uploaded.isNotEmpty && owner == client.auth.currentUser?.id) {
        try {
          await storage.remove(uploaded);
        } catch (_) {
          // Submitted proof cannot be removed through the client.
        }
      }
      if (mounted) {
        setState(() {
          reports = _load(client, 'my_instagram_username_reports');
          message = switch (error) {
            PostgrestException(:final message) when error.code == 'P0001' =>
              message,
            FormatException(:final message) => message,
            _ => t(
              'Could not submit the report. Check My reports before retrying.',
              'റിപ്പോർട്ട് അയയ്ക്കാനായില്ല. വീണ്ടും ശ്രമിക്കുന്നതിന് മുമ്പ് My reports പരിശോധിക്കുക.',
            ),
          };
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String statusLabel(Object? status) => switch (status) {
    'approved' => t(
      'Approved. Use Add Instagram username to claim it.',
      'അംഗീകരിച്ചു. Add Instagram username വഴി ചേർക്കുക.',
    ),
    'pending' => t('Awaiting admin review', 'Admin പരിശോധന കാത്തിരിക്കുന്നു'),
    'rejected' => t('Rejected', 'നിരസിച്ചു'),
    'claimed' => t('Username added', 'Username ചേർത്തു'),
    _ => t(
      'Username link changed. Submit again if needed.',
      'Username link മാറി. ആവശ്യമെങ്കിൽ വീണ്ടും റിപ്പോർട്ട് ചെയ്യുക.',
    ),
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        t('Report a linked username', 'ചേർത്ത username റിപ്പോർട്ട് ചെയ്യുക'),
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              t(
                'Report your Instagram username if it is linked to another Freelan Space account. Upload a screenshot and a screen recording that show you control the Instagram account.',
                'നിങ്ങളുടെ Instagram username മറ്റൊരു Freelan Space അക്കൗണ്ടിൽ ചേർത്തിട്ടുണ്ടെങ്കിൽ റിപ്പോർട്ട് ചെയ്യുക. Instagram അക്കൗണ്ട് നിങ്ങളുടെ നിയന്ത്രണത്തിലാണെന്ന് കാണിക്കുന്ന screenshot-ഉം screen recording-ഉം നൽകുക.',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: username,
              enabled: !busy,
              maxLength: 31,
              decoration: const InputDecoration(
                labelText: 'Instagram username',
                prefixText: '@',
              ),
            ),
            OutlinedButton.icon(
              onPressed: busy || picking ? null : () => pick(false),
              icon: const Icon(Icons.image_outlined),
              label: Text(
                screenshot?.name ??
                    t(
                      'Choose screenshot (PNG/JPG, 5 MB)',
                      'Screenshot തിരഞ്ഞെടുക്കുക (PNG/JPG, 5 MB)',
                    ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: busy || picking ? null : () => pick(true),
              icon: const Icon(Icons.video_file_outlined),
              label: Text(
                recording?.name ??
                    t(
                      'Choose screen recording (MP4, 20 MB)',
                      'Screen recording തിരഞ്ഞെടുക്കുക (MP4, 20 MB)',
                    ),
              ),
            ),
            FilledButton(
              onPressed:
                  busy || picking || screenshot == null || recording == null
                  ? null
                  : submit,
              child: Text(
                busy
                    ? t('Uploading…', 'അപ്‌ലോഡ് ചെയ്യുന്നു…')
                    : t('Submit report', 'റിപ്പോർട്ട് അയയ്ക്കുക'),
              ),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(message!, semanticsLabel: message!),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('My reports', 'എന്റെ റിപ്പോർട്ടുകൾ')),
              trailing: IconButton(
                onPressed: busy
                    ? null
                    : () => setState(
                        () => reports = _load(
                          widget.client,
                          'my_instagram_username_reports',
                        ),
                      ),
                icon: const Icon(Icons.refresh),
                tooltip: t('Refresh', 'പുതുക്കുക'),
              ),
            ),
            FutureBuilder(
              future: reports,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    t(
                      'Could not load reports. Refresh to retry.',
                      'റിപ്പോർട്ടുകൾ ലഭ്യമായില്ല. വീണ്ടും ശ്രമിക്കുക.',
                    ),
                  );
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                if (snapshot.data!.isEmpty) {
                  return Text(t('No reports yet.', 'റിപ്പോർട്ടുകളില്ല.'));
                }
                return Column(
                  children: [
                    for (final row in snapshot.data!)
                      ListTile(
                        title: Text('@${row['handle']}'),
                        subtitle: Text(statusLabel(row['status'])),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class AdminInstagramUsernameReportsPage extends StatefulWidget {
  const AdminInstagramUsernameReportsPage({
    super.key,
    required this.client,
    required this.canEdit,
  });

  final SupabaseClient client;
  final bool canEdit;

  @override
  State<AdminInstagramUsernameReportsPage> createState() =>
      _AdminInstagramUsernameReportsPageState();
}

class _AdminInstagramUsernameReportsPageState
    extends State<AdminInstagramUsernameReportsPage> {
  late var reports = load();
  Future<List<Map>> load() =>
      _load(widget.client, 'admin_instagram_username_reports');

  Future<void> inspect(Map row) async {
    final decided = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReviewDialog(
        client: widget.client,
        canEdit: widget.canEdit,
        row: row,
      ),
    );
    if (mounted && decided == true) setState(() => reports = load());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Instagram username reports'),
      actions: [
        IconButton(
          onPressed: () => setState(() => reports = load()),
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
    ),
    body: FutureBuilder(
      future: reports,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => reports = load()),
              child: const Text('Could not load reports. Retry'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snapshot.data!;
        if (rows.isEmpty) {
          return const Center(
            child: Text('No pending Instagram username reports.'),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            return Card(
              child: ListTile(
                leading: const Icon(Icons.alternate_email),
                title: Text('@${row['handle']}'),
                subtitle: Text(
                  '${row['email'] ?? row['user_id']}\n${row['created_at']}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => inspect(row),
              ),
            );
          },
        );
      },
    ),
  );
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({
    required this.client,
    required this.canEdit,
    required this.row,
  });
  final SupabaseClient client;
  final bool canEdit;
  final Map row;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  late var screenshot = loadScreenshot();
  bool busy = false, recordingOpened = false, confirmed = false;
  String? error;

  Future<Uint8List> loadScreenshot() async {
    final path = widget.row['screenshot'] as String;
    final bytes = await widget.client.storage.from(_bucket).download(path);
    await validateEvidenceImage(bytes, maxBytes: _imageLimit);
    return bytes;
  }

  Future<void> openRecording() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final path = "${widget.row['user_id']}/${widget.row['id']}/recording.mp4";
      final signed = await widget.client.storage
          .from(_bucket)
          .createSignedUrl(path, 120);
      if (!mounted) return;
      if (!await launchUrl(
        Uri.parse(signed),
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('Cannot open recording');
      }
      if (mounted) setState(() => recordingOpened = true);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not open the recording. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decide(bool approve) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.client.rpc(
        'admin_decide_instagram_username_report',
        params: {'p_id': widget.row['id'], 'p_approve': approve},
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is PostgrestException && e.code == 'P0001'
              ? e.message
              : 'Could not save the decision. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: FutureBuilder(
      future: screenshot,
      builder: (context, snapshot) => AlertDialog(
        title: Text('Review @${widget.row['handle']}'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Reported by ${widget.row['email'] ?? widget.row['user_id']}',
              ),
              const SizedBox(height: 12),
              if (snapshot.hasData)
                SizedBox(
                  height: 280,
                  child: InteractiveViewer(
                    child: Image.memory(snapshot.data!, fit: BoxFit.contain),
                  ),
                )
              else if (snapshot.hasError)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() => screenshot = loadScreenshot()),
                  child: const Text('Screenshot unavailable. Retry'),
                )
              else
                const LinearProgressIndicator(),
              OutlinedButton.icon(
                onPressed: busy ? null : openRecording,
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Open screen recording'),
              ),
              if (widget.canEdit)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: confirmed,
                  onChanged: busy || !snapshot.hasData || !recordingOpened
                      ? null
                      : (value) => setState(() => confirmed = value == true),
                  title: const Text(
                    'I verified control of this Instagram username',
                  ),
                  subtitle: const Text(
                    'After approval, the reporter can claim the username. Claiming it removes the previous link.',
                  ),
                ),
              if (error != null) Text(error!),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (widget.canEdit) ...[
            OutlinedButton(
              onPressed: busy ? null : () => decide(false),
              child: const Text('Reject'),
            ),
            FilledButton(
              onPressed: busy || !snapshot.hasData || !confirmed
                  ? null
                  : () => decide(true),
              child: const Text('Approve'),
            ),
          ],
        ],
      ),
    ),
  );
}
