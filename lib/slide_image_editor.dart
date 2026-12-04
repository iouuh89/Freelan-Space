import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Crops the selected image to the Home aspect ratio and encodes a bounded PNG.
Future<Uint8List?> editSlideImage(BuildContext context, Uint8List bytes) async {
  var alignment = 0.0;
  return showDialog<Uint8List>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Crop and compress'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Move the crop to choose the visible area.'),
              const SizedBox(height: 12),
              AspectRatio(
                aspectRatio: 2.25,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    alignment: Alignment(alignment, alignment),
                  ),
                ),
              ),
              Slider(
                value: alignment,
                min: -1,
                max: 1,
                label: 'Crop position',
                onChanged: (v) => setState(() => alignment = v),
              ),
              const Text(
                'The image is resized to fit the 512 KB upload limit.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final result = await cropSlideImage(bytes, alignment);
                if (dialogContext.mounted) Navigator.pop(dialogContext, result);
              } catch (_) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(
                      content: Text('Unable to process this image.'),
                    ),
                  );
                }
              }
            },
            child: const Text('Use image'),
          ),
        ],
      ),
    ),
  );
}

Future<Uint8List> cropSlideImage(Uint8List bytes, double alignment) async {
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: 1600,
    allowUpscaling: false,
  );
  ui.Image? image;
  try {
    image = (await codec.getNextFrame()).image;
    final width = image.width.toDouble(), height = image.height.toDouble();
    final cropWidth = width / height > 2.25 ? height * 2.25 : width;
    final cropHeight = cropWidth / 2.25;
    final factor = (alignment.clamp(-1.0, 1.0) + 1) / 2;
    final source = Rect.fromLTWH(
      (width - cropWidth) * factor,
      (height - cropHeight) * factor,
      cropWidth,
      cropHeight,
    );
    for (final outWidth in [1080, 900, 720, 540, 360]) {
      final outHeight = (outWidth / 2.25).round();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        source,
        Rect.fromLTWH(0, 0, outWidth.toDouble(), outHeight.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      try {
        final output = await picture.toImage(outWidth, outHeight);
        try {
          final data = await output.toByteData(format: ui.ImageByteFormat.png);
          if (data != null && data.lengthInBytes <= 524288) {
            return data.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          }
        } finally {
          output.dispose();
        }
      } finally {
        picture.dispose();
      }
    }
    throw const FormatException('Unable to compress image');
  } finally {
    image?.dispose();
    codec.dispose();
  }
}
