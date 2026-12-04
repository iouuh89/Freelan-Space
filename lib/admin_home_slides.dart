import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_operations.dart';
import 'home_slides.dart';
import 'evidence_image.dart';
import 'slide_image_editor.dart';

class AdminHomeSlidesPage extends StatefulWidget {
  const AdminHomeSlidesPage({
    super.key,
    required this.client,
    required this.canEdit,
    this.gateway,
    this.verifyChange,
    this.chooseImage,
    this.saveImage,
  });
  final SupabaseClient client;
  final bool canEdit;
  final HomeSlidesGateway? gateway;
  final Future<bool> Function()? verifyChange;
  final Future<XFile?> Function()? chooseImage;
  final Future<void> Function(Uint8List bytes, String extension)? saveImage;
  @override
  State<AdminHomeSlidesPage> createState() => _AdminHomeSlidesPageState();
}

class _AdminHomeSlidesPageState extends State<AdminHomeSlidesPage> {
  late final HomeSlidesGateway gateway =
      widget.gateway ?? HomeSlidesGateway(widget.client);
  List<HomeSlide> slides = [];
  final title = TextEditingController();
  final keys = <String, GlobalKey>{};
  Uint8List? selected;
  String? mime, message;
  bool busy = false, loading = true, failed = false;
  String query = '', filter = 'all';
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> reload() async {
    try {
      final rows = await gateway.load(admin: true);
      if (mounted) {
        setState(() {
          slides = rows;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          message = 'Unable to load slides. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> choose() async {
    try {
      final file =
          await (widget.chooseImage?.call() ??
              openFile(
                acceptedTypeGroups: [
                  const XTypeGroup(
                    label: 'PNG or JPEG',
                    extensions: ['png', 'jpg', 'jpeg'],
                  ),
                ],
              ));
      if (file == null || !mounted) return;
      if (await file.length() > 5 * 1024 * 1024) {
        throw const FormatException('Image too large');
      }
      final bytes = await file.readAsBytes();
      final type =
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
      if (type == null) throw const FormatException('Invalid image');
      // Bound and validate before decoding and showing an untrusted image.
      await validateEvidenceImage(bytes, maxBytes: 5 * 1024 * 1024);
      if (mounted) {
        setState(() {
          selected = bytes;
          mime = type;
          message = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Choose a valid PNG or JPEG image up to 5 MB and 4096 pixels per side.',
        );
      }
    }
  }

  Future<void> change(Future<void> Function() action, String success) async {
    if (busy || !widget.canEdit) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (!await (widget.verifyChange?.call() ??
          verifyAdminMfa(context, widget.client))) {
        return;
      }
      if (!mounted) return;
      await action();
      if (!mounted) return;
      await reload();
      if (mounted && !failed) setState(() => message = success);
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Unable to update slides. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> upload({bool draft = false}) async {
    if (slides.where((slide) => slide.kind == 'image').length >= 8) {
      setState(
        () => message =
            'You can add up to eight images. Delete one before adding another.',
      );
      return;
    }
    final bytes = selected, type = mime, name = title.text.trim();
    if (bytes == null ||
        type == null ||
        name.isEmpty ||
        name.length > 80 ||
        bytes.length > 524288) {
      setState(
        () => message = 'Enter a title and choose an image up to 512 KB. Use Crop & compress if needed.',
      );
      return;
    }
    await change(() async {
      if (draft) {
        await gateway.createDraft(name, type, bytes);
      } else {
        await gateway.add(name, type, bytes);
      }
      if (mounted) {
        title.clear();
        setState(() {
          selected = null;
          mime = null;
        });
      }
    }, draft ? 'Draft saved.' : 'Slide added.');
  }

  Future<void> download(HomeSlide slide) async {
    try {
      Uint8List bytes;
      String extension;
      if (slide.image != null) {
        bytes = slide.image!;
        extension = slide.mime == 'image/jpeg' ? 'jpg' : 'png';
      } else {
        final boundary =
            keys[slide.id]?.currentContext?.findRenderObject()
                as RenderRepaintBoundary?;
        if (boundary == null) throw StateError('Preview not ready');
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('Image unavailable');
          bytes = data.buffer.asUint8List();
        } finally {
          image.dispose();
        }
        extension = 'png';
      }
      if (widget.saveImage != null) {
        await widget.saveImage!(bytes, extension);
      } else {
        final path = await getSaveLocation(
          suggestedName: 'freelan-${slide.kind}.$extension',
          acceptedTypeGroups: [
            XTypeGroup(label: 'Image', extensions: [extension]),
          ],
        );
        if (path == null) return;
        await XFile.fromData(
          bytes,
          mimeType: extension == 'jpg' ? 'image/jpeg' : 'image/png',
        ).saveTo(path.path);
      }
      if (mounted) setState(() => message = 'Slide saved.');
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Unable to save the slide. Try again.');
      }
    }
  }

  String status(HomeSlide s) {
    final now = DateTime.now();
    if (s.isDraft) return 'Draft';
    if (!s.enabled) return 'Hidden';
    if (s.startsAt != null && s.startsAt!.isAfter(now)) return 'Scheduled';
    if (s.endsAt != null && !s.endsAt!.isAfter(now)) return 'Expired';
    return 'Visible';
  }

  Future<void> cropSelected() async {
    if (selected == null) return;
    final result = await editSlideImage(context, selected!);
    if (result != null && mounted) {
      setState(() {
        selected = result;
        mime = 'image/png';
        message = null;
      });
    }
  }

  Future<void> preview(HomeSlide slide) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Phone preview'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Home'),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: AspectRatio(
                  aspectRatio: 2.25,
                  child: HomeSlideArt(slide: slide),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Action: ${slide.kind == 'referral'
                    ? 'referrals'
                    : slide.kind == 'earnings'
                    ? 'tasks'
                    : slide.destination == 'none'
                    ? 'None'
                    : slide.destination}',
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
      ),
    );
  }

  Future<void> edit(HomeSlide slide) async {
    final previousImage = selected, previousMime = mime;
    selected = null;
    mime = null;
    final name = TextEditingController(text: slide.title);
    var destination = slide.destination;
    var state = slide.isDraft
        ? 'Draft'
        : slide.enabled
        ? 'Published'
        : 'Hidden';
    DateTime? starts = slide.startsAt?.toLocal(),
        ends = slide.endsAt?.toLocal();
    var saved = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) {
          Future<DateTime?> chooseDate(DateTime? value) async {
            final now = DateTime.now();
            final date = await showDatePicker(
              context: context,
              initialDate: value ?? now,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (date == null || !context.mounted) return value;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay.fromDateTime(value ?? now),
            );
            if (time == null) return value;
            return DateTime(
              date.year,
              date.month,
              date.day,
              time.hour,
              time.minute,
            );
          }

          String dateLabel(DateTime? value) => value == null
              ? 'Not set'
              : '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
          return AlertDialog(
            title: Text('Edit ${slide.title}'),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: name,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'Slide title',
                      ),
                    ),
                    const SizedBox(height: 8),
                    AspectRatio(
                      aspectRatio: 2.25,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: HomeSlideArt(
                          slide: HomeSlide(
                            id: slide.id,
                            kind: slide.kind,
                            title: name.text,
                            image: selected ?? slide.image,
                            mime: mime ?? slide.mime,
                          ),
                        ),
                      ),
                    ),
                    if (slide.kind == 'image')
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: () async {
                              await choose();
                              if (context.mounted) updateDialog(() {});
                            },
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('Replace image'),
                          ),
                          if (selected != null)
                            TextButton.icon(
                              onPressed: () async {
                                await cropSelected();
                                if (context.mounted) updateDialog(() {});
                              },
                              icon: const Icon(Icons.crop),
                              label: const Text('Crop & compress'),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: state,
                      decoration: const InputDecoration(
                        labelText: 'Publishing status',
                      ),
                      items: ['Draft', 'Published', 'Hidden']
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                      onChanged: (v) => updateDialog(() => state = v!),
                    ),
                    const SizedBox(height: 12),
                    if (slide.kind == 'image')
                      DropdownButtonFormField<String>(
                        initialValue: destination,
                        decoration: const InputDecoration(
                          labelText: 'When tapped, open',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'none',
                            child: Text('No action'),
                          ),
                          DropdownMenuItem(
                            value: 'tasks',
                            child: Text('Tasks'),
                          ),
                          DropdownMenuItem(
                            value: 'wallet',
                            child: Text('Wallet'),
                          ),
                          DropdownMenuItem(
                            value: 'referrals',
                            child: Text('Referrals'),
                          ),
                          DropdownMenuItem(
                            value: 'campaigns',
                            child: Text('Campaigns'),
                          ),
                        ],
                        onChanged: (v) => updateDialog(() => destination = v!),
                      ),
                    const SizedBox(height: 12),
                    const Text('Schedule (your local time; end is exclusive)'),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Start: ${dateLabel(starts)}'),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Set start',
                            onPressed: () async {
                              final v = await chooseDate(starts);
                              if (context.mounted) {
                                updateDialog(() => starts = v);
                              }
                            },
                            icon: const Icon(Icons.event),
                          ),
                          IconButton(
                            tooltip: 'Clear start',
                            onPressed: () => updateDialog(() => starts = null),
                            icon: const Icon(Icons.clear),
                          ),
                        ],
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('End: ${dateLabel(ends)}'),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Set end',
                            onPressed: () async {
                              final v = await chooseDate(ends);
                              if (context.mounted) updateDialog(() => ends = v);
                            },
                            icon: const Icon(Icons.event),
                          ),
                          IconButton(
                            tooltip: 'Clear end',
                            onPressed: () => updateDialog(() => ends = null),
                            icon: const Icon(Icons.clear),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (name.text.trim().isEmpty ||
                      (starts != null &&
                          ends != null &&
                          !starts!.isBefore(ends!)) ||
                      (selected != null && selected!.length > 524288)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Check the title, schedule and 512 KB image limit.',
                        ),
                      ),
                    );
                    return;
                  }
                  saved = true;
                  Navigator.pop(dialogContext);
                },
                child: const Text('Save changes'),
              ),
            ],
          );
        },
      ),
    );
    if (saved && mounted) {
      final replacement = selected,
          replacementMime = selected == null ? null : mime;
      await change(
        () => gateway.update(
          slide,
          title: name.text.trim(),
          image: replacement,
          mime: replacementMime,
          draft: state == 'Draft',
          enabled: state == 'Published',
          startsAt: starts,
          endsAt: ends,
          destination: destination,
        ),
        'Slide updated.',
      );
    }
    name.dispose();
    selected = previousImage;
    mime = previousMime;
    if (mounted) setState(() {});
  }

  Future<void> reorder(String dragged, String target) async {
    if (dragged == target || busy || query.isNotEmpty || filter != 'all') {
      return;
    }
    final reordered = List<HomeSlide>.of(slides);
    final index = reordered.indexWhere((s) => s.id == dragged);
    if (index < 0) return;
    final destination = reordered.indexWhere((s) => s.id == target);
    if (destination < 0) return;
    final item = reordered.removeAt(index);
    reordered.insert(destination, item);
    await change(() => gateway.reorder(reordered), 'Slide order updated.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Home slideshow'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: busy ? null : reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Home slideshow',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Manage the slides shown on the user home page. Download any slide as an image.',
            ),
            const SizedBox(height: 20),
            if (!loading && !failed) ...[
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xff37129a), Color(0xff7848dc)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SLIDESHOW STUDIO',
                      style: TextStyle(
                        color: Color(0xffe3d6ff),
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Your Home, curated',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Plan, publish and measure your slides in one place.',
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final item in [
                          ('Total', slides.length),
                          (
                            'Visible',
                            slides.where((s) => status(s) == 'Visible').length,
                          ),
                          (
                            'Scheduled',
                            slides
                                .where((s) => status(s) == 'Scheduled')
                                .length,
                          ),
                          (
                            'Draft',
                            slides.where((s) => status(s) == 'Draft').length,
                          ),
                          (
                            'Hidden',
                            slides.where((s) => status(s) == 'Hidden').length,
                          ),
                        ])
                          Container(
                            width: 120,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.$2}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  item.$1,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            if (widget.canEdit)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Add a slide',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Add up to eight PNG or JPEG images, each up to 512 KB. Wide images work best.',
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: title,
                        maxLength: 80,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          labelText: 'Slide title',
                        ),
                      ),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: busy ? null : choose,
                            icon: const Icon(Icons.image_outlined),
                            label: Text(
                              selected == null
                                  ? 'Choose image'
                                  : 'Change image',
                            ),
                          ),
                          if (selected != null) const Text('Image selected'),
                          if (selected != null)
                            OutlinedButton.icon(
                              onPressed: busy ? null : cropSelected,
                              icon: const Icon(Icons.crop),
                              label: const Text('Crop & compress'),
                            ),
                          if (selected != null)
                            Text('${(selected!.length / 1024).ceil()} KB'),
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => upload(draft: true),
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('Save draft'),
                          ),

                          FilledButton.icon(
                            onPressed: busy ? null : upload,
                            icon: const Icon(Icons.add),
                            label: const Text('Add slide'),
                          ),
                        ],
                      ),
                      if (selected != null) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: AspectRatio(
                              aspectRatio: 2.25,
                              child: HomeSlideArt(
                                slide: HomeSlide(
                                  id: 'preview',
                                  kind: 'image',
                                  title: 'Preview',
                                  image: selected,
                                  mime: mime,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Semantics(liveRegion: true, child: Text(message!)),
              ),
            if (loading)
              const Center(child: CircularProgressIndicator())
            else if (failed)
              TextButton(
                onPressed: busy ? null : reload,
                child: const Text('Retry'),
              )
            else ...[
              const SizedBox(height: 18),
              Text(
                'Slide library',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Drag the handle to reorder. Views and clicks count unique users over the last 30 days.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 320,
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search slides',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) =>
                          setState(() => query = v.trim().toLowerCase()),
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      initialValue: filter,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items:
                          [
                                'all',
                                'Visible',
                                'Scheduled',
                                'Draft',
                                'Hidden',
                                'Expired',
                              ]
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(s == 'all' ? 'All slides' : s),
                                ),
                              )
                              .toList(),
                      onChanged: (v) => setState(() => filter = v!),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (slides.isEmpty)
                const Text('No slides. Add an image to show on Home.'),
              if (slides.isNotEmpty &&
                  !slides.any(
                    (s) =>
                        s.title.toLowerCase().contains(query) &&
                        (filter == 'all' || status(s) == filter),
                  ))
                const Text('No slides match these filters.'),
              for (final slide in slides.where(
                (s) =>
                    s.title.toLowerCase().contains(query) &&
                    (filter == 'all' || status(s) == filter),
              ))
                DragTarget<String>(
                  onWillAcceptWithDetails: (details) =>
                      widget.canEdit &&
                      !busy &&
                      filter == 'all' &&
                      query.isEmpty &&
                      details.data != slide.id,
                  onAcceptWithDetails: (details) =>
                      reorder(details.data, slide.id),
                  builder: (context, candidates, rejected) => Card(
                    color: candidates.isNotEmpty
                        ? const Color(0xffeee6ff)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            slide.title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: RepaintBoundary(
                              key: keys.putIfAbsent(
                                slide.id,
                                () => GlobalKey(),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: AspectRatio(
                                  aspectRatio: 2.25,
                                  child: HomeSlideArt(slide: slide),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              Chip(label: Text(status(slide))),
                              Text(
                                '${slide.viewers} viewers · ${slide.clickers} clickers',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (widget.canEdit &&
                                  filter == 'all' &&
                                  query.isEmpty)
                                Draggable<String>(
                                  data: slide.id,
                                  feedback: Material(
                                    elevation: 6,
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Text(slide.title),
                                    ),
                                  ),
                                  childWhenDragging: const Icon(
                                    Icons.drag_indicator,
                                    color: Colors.grey,
                                  ),
                                  child: const Tooltip(
                                    message: 'Drag to reorder',
                                    child: Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(Icons.drag_indicator),
                                    ),
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => preview(slide),
                                icon: const Icon(Icons.phone_android),
                                label: const Text('Preview'),
                              ),
                              if (widget.canEdit)
                                OutlinedButton.icon(
                                  onPressed: busy ? null : () => edit(slide),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: const Text('Edit'),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => download(slide),
                                icon: const Icon(Icons.download_outlined),
                                label: const Text('Download'),
                              ),
                              if (widget.canEdit)
                                OutlinedButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () => change(
                                          () => gateway.setEnabled(
                                            slide,
                                            !slide.enabled,
                                          ),
                                          slide.enabled
                                              ? 'Slide hidden.'
                                              : 'Slide visible.',
                                        ),
                                  icon: Icon(
                                    slide.enabled
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                  label: Text(slide.enabled ? 'Hide' : 'Show'),
                                ),
                              if (widget.canEdit)
                                TextButton.icon(
                                  onPressed: busy
                                      ? null
                                      : () async {
                                          final confirmed = await showDialog<bool>(
                                            context: context,
                                            builder: (c) => AlertDialog(
                                              title: const Text(
                                                'Delete slide?',
                                              ),
                                              content: Text(
                                                'Delete "${slide.title}" permanently? You can hide it instead if you may need it again.',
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
                                          if (confirmed == true && mounted) {
                                            await change(
                                              () => gateway.delete(slide),
                                              'Slide deleted.',
                                            );
                                          }
                                        },
                                  icon: const Icon(Icons.delete_outline),
                                  label: const Text('Delete'),
                                ),
                              if (widget.canEdit) ...[
                                IconButton(
                                  tooltip: 'Move up',
                                  onPressed: busy || slides.first.id == slide.id
                                      ? null
                                      : () => change(
                                          () => gateway.move(slide, -1),
                                          'Slide moved.',
                                        ),
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip: 'Move down',
                                  onPressed: busy || slides.last.id == slide.id
                                      ? null
                                      : () => change(
                                          () => gateway.move(slide, 1),
                                          'Slide moved.',
                                        ),
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}
