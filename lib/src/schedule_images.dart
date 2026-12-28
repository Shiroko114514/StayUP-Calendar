import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only store generated IDs in the schedule. Never keep a picker URI or access
/// a path supplied in an imported schedule.
class ScheduleImages {
  const ScheduleImages({this.directory});
  final Directory? directory;

  static bool validId(String id) => RegExp(r'^[0-9]{1,20}$').hasMatch(id);

  Future<File> _file(String id) async {
    // Android's filesDir is published by this app's DocumentsProvider.
    final root =
        directory ??
        (Platform.isAndroid
            ? await getApplicationDocumentsDirectory()
            : await getApplicationSupportDirectory());
    return File('${root.path}/schedule_backgrounds/$id.png');
  }

  Future<Uint8List?> recover() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final result = await ImagePicker().retrieveLostData();
    if (result.exception != null) throw result.exception!;
    final files = result.files;
    if (files == null || files.isEmpty) return null;
    return prepare(files.first);
  }

  Future<Uint8List?> pick() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
      maxWidth: 1920,
      maxHeight: 1920,
    );
    return image == null ? null : prepare(image);
  }

  /// Validate before replacing a working image. Keep only a bounded, static
  /// frame, without the source file's metadata.
  Future<Uint8List> prepare(XFile image) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      await image.readAsBytes(),
    );
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final scale = math.min(
          1.0,
          (kIsWeb ? 960 : 1920) / math.max(width, height),
        );
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (png == null) throw const FormatException('Image encoding failed');
        return Uint8List.sublistView(png);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<String> write(Uint8List bytes) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('schedule_image_$id', base64Encode(bytes))) {
        throw StateError('Image storage unavailable');
      }
    } else {
      final file = await _file(id);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    }
    return id;
  }

  Future<Uint8List?> read(String id) async {
    if (!validId(id)) return null;
    if (kIsWeb) {
      final data = (await SharedPreferences.getInstance()).getString(
        'schedule_image_$id',
      );
      return data == null ? null : base64Decode(data);
    }
    final file = await _file(id);
    return await file.exists() ? file.readAsBytes() : null;
  }

  Future<void> remove(String id) async {
    if (!validId(id)) return;
    if (kIsWeb) {
      await (await SharedPreferences.getInstance()).remove(
        'schedule_image_$id',
      );
    } else {
      final file = await _file(id);
      if (await file.exists()) await file.delete();
    }
  }
}
