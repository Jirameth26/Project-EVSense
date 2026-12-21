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
    this.subtitle = 'แนะนำให้ถ่ายรูปหน้าปัดไว้ตรวจสอบย้อนหลัง',
  });

  final String title;
  final String? photoPath;
  final bool isCapturing;
  final VoidCallback onCapture;
  final VoidCallback onRemove;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoPath != null && photoPath!.isNotEmpty;
    final photoFile = hasPhoto ? File(photoPath!) : null;
    final fileExists = photoFile != null && photoFile.existsSync();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasPhoto ? AppColors.secondary : AppColors.border,
          width: hasPhoto ? 1.4 : 1,
        ),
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
                color: hasPhoto ? AppColors.secondary : AppColors.textSecondary,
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
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: 12.5,
                ),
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
                      child: const Text('บันทึกรูปภาพแล้ว'),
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
                        'แนบรูปถ่ายหน้าปัดแล้ว',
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
                  label: const Text('ถ่ายใหม่'),
                ),
                TextButton.icon(
                  onPressed: isCapturing ? null : onRemove,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('ลบรูป'),
                ),
              ],
            ),
          ] else ...[
            OutlinedButton.icon(
              onPressed: isCapturing ? null : onCapture,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.secondary,
                side: const BorderSide(color: AppColors.secondary, width: 1.3),
              ),
              icon: isCapturing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.camera_alt_rounded),
              label: Text(
                isCapturing ? 'กำลังบีบอัดรูปภาพ...' : 'ถ่ายรูปหน้าปัด (ไม่บังคับ)',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
