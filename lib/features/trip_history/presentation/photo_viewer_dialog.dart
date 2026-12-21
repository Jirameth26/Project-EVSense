import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';

/// Opens a full-screen pinch-to-zoom viewer for a dashboard photo so the user
/// can verify ground-truth numbers against the actual car cluster display.
Future<void> showDashboardPhotoViewer(
  BuildContext context, {
  required String title,
  required String photoPath,
  String? subtitle,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    builder: (_) => DashboardPhotoViewerDialog(
      title: title,
      photoPath: photoPath,
      subtitle: subtitle,
    ),
  );
}

class DashboardPhotoViewerDialog extends StatelessWidget {
  const DashboardPhotoViewerDialog({
    super.key,
    required this.title,
    required this.photoPath,
    this.subtitle,
  });

  final String title;
  final String photoPath;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final file = File(photoPath);
    final exists = file.existsSync();

    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: Colors.black.withValues(alpha: 0.7),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('photo_viewer_close_button'),
                    tooltip: 'ปิด',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Expanded(
              child: exists
                  ? InteractiveViewer(
                      key: const ValueKey('photo_interactive_viewer'),
                      minScale: 1.0,
                      maxScale: 5.0,
                      child: Center(
                        child: Image.file(
                          file,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) =>
                              const _PhotoUnavailablePlaceholder(),
                        ),
                      ),
                    )
                  : const _PhotoUnavailablePlaceholder(),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: Colors.black.withValues(alpha: 0.7),
              child: const Text(
                'ใช้สองนิ้วจีบเพื่อซูมเข้า-ออก เพื่อตรวจสอบตัวเลขบนหน้าปัดรถ',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoUnavailablePlaceholder extends StatelessWidget {
  const _PhotoUnavailablePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.broken_image_outlined,
            color: AppColors.textSecondary,
            size: 48,
          ),
          SizedBox(height: 10),
          Text(
            'ไม่พบไฟล์รูปภาพในเครื่อง',
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
