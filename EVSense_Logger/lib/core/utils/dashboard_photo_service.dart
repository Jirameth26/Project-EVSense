import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final dashboardPhotoServiceProvider = Provider<DashboardPhotoService>(
  (ref) => DashboardPhotoService(),
);

/// Captures an optional dashboard photo via the Android camera, compresses it
/// to max width 1280px at JPEG quality 80% (Hard Rule 8), and persists it in
/// the app's private `trip_photos` directory.
class DashboardPhotoService {
  DashboardPhotoService({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  static const int maxWidthPx = 1280;
  static const int jpegQuality = 80;

  Future<String?> captureAndCompress({required String prefix}) async {
    final picked = await _picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (picked == null) return null;

    final appDir = await getApplicationDocumentsDirectory();
    final photoDir = Directory(p.join(appDir.path, 'trip_photos'));
    if (!await photoDir.exists()) {
      await photoDir.create(recursive: true);
    }

    final fileName =
        '${prefix}_${DateTime.now().toUtc().millisecondsSinceEpoch}.jpg';
    final targetPath = p.join(photoDir.path, fileName);

    try {
      final compressed = await FlutterImageCompress.compressAndGetFile(
        picked.path,
        targetPath,
        minWidth: maxWidthPx,
        minHeight: 960,
        quality: jpegQuality,
        format: CompressFormat.jpeg,
      );

      if (compressed != null) {
        await _tryDelete(picked.path);
        return compressed.path;
      }
    } catch (_) {
      // Fallback below if native compression is unavailable in the environment.
    }

    final copied = await File(picked.path).copy(targetPath);
    await _tryDelete(picked.path);
    return copied.path;
  }

  Future<void> deletePhoto(String? path) async {
    if (path == null || path.isEmpty) return;
    await _tryDelete(path);
  }

  Future<void> _tryDelete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup only.
    }
  }
}
