import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';

/// Optional dashboard photo capture card (Start or End trip).
///
/// Always optional (Hard Rule 8): users can skip taking a photo, or capture,
/// preview a thumbnail, retake, or remove the photo.
class DashboardPhotoCard extends StatelessWidget {
  const DashboardPhotoCard({
    super.key,
    required this.title,
    required this.photoPath,
    required this.isCapturing,
    required this.onCapture,
    required this.onRemove,
    this.subtitle = 'Recommended for verifying dashboard readings later',
    this.compact = false,
  });

  final String title;
  final String? photoPath;
  final bool isCapturing;
  final VoidCallback onCapture;
  final VoidCallback onRemove;
  final String subtitle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoPath != null && photoPath!.isNotEmpty;
    final photoFile = hasPhoto ? File(photoPath!) : null;
    final fileExists = photoFile != null && photoFile.existsSync();

    if (compact) {
      return CustomPaint(
        foregroundPainter: _DashedRRectPainter(
          color: hasPhoto ? AppColors.primary : const Color(0xFFCBD5E1),
          radius: 14,
        ),
        child: Material(
          color: hasPhoto ? AppColors.primarySurface : AppColors.background,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: isCapturing ? null : onCapture,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: hasPhoto
                  ? Row(
                      children: [
                        if (fileExists)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(
                              photoFile,
                              width: 56,
                              height: 36,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.image_outlined,
                                color: AppColors.primaryDark,
                                size: 22,
                              ),
                            ),
                          )
                        else
                          const Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.primaryDark,
                            size: 20,
                          ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Dashboard photo attached',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Retake',
                          visualDensity: VisualDensity.compact,
                          onPressed: isCapturing ? null : onCapture,
                          icon: const Icon(
                            Icons.camera_alt_outlined,
                            size: 20,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove photo',
                          visualDensity: VisualDensity.compact,
                          onPressed: isCapturing ? null : onRemove,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        isCapturing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.camera_alt_outlined,
                                color: AppColors.textSecondary,
                                size: 20,
                              ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isCapturing ? 'Compressing photo...' : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Capture',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryButton,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      );
    }

    return CustomPaint(
      foregroundPainter: _DashedRRectPainter(
        color: hasPhoto ? AppColors.primary : const Color(0xFFCBD5E1),
        radius: 16,
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: hasPhoto ? AppColors.primarySurface : AppColors.background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  hasPhoto
                      ? Icons.check_circle_rounded
                      : Icons.photo_camera_outlined,
                  color: hasPhoto ? AppColors.primary : AppColors.textSecondary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            if (hasPhoto) ...[
              if (fileExists)
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.file(
                      photoFile,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: AppColors.surface,
                        alignment: Alignment.center,
                        child: const Text('Photo saved'),
                      ),
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.secondarySurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.image_outlined, color: AppColors.secondary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Dashboard photo attached',
                          style: TextStyle(
                            color: AppColors.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: isCapturing ? null : onCapture,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Retake'),
                  ),
                  TextButton.icon(
                    onPressed: isCapturing ? null : onRemove,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Remove'),
                  ),
                ],
              ),
            ] else ...[
              OutlinedButton.icon(
                onPressed: isCapturing ? null : onCapture,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border, width: 1.3),
                ),
                icon: isCapturing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.camera_alt_rounded),
                label: Text(
                  isCapturing
                      ? 'Compressing photo...'
                      : 'Take Dashboard Photo (Optional)',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Thin dashed rounded-rect outline for the dashboard photo frame.
class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.7),
          Radius.circular(radius),
        ),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 6).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 10;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter old) =>
      old.color != color || old.radius != radius;
}
