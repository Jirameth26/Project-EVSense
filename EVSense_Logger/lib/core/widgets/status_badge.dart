import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';

enum StatusTone { success, info, warning, danger, neutral }

/// High-contrast pill badge designed for sunlight readability on a car mount.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg, Color border) = switch (tone) {
      StatusTone.success => (
          AppColors.primaryDark,
          AppColors.primarySurface,
          AppColors.primary,
        ),
      StatusTone.info => (
          AppColors.secondary,
          AppColors.secondarySurface,
          AppColors.secondary,
        ),
      StatusTone.warning => (
          AppColors.warningDark,
          AppColors.warningSurface,
          AppColors.warning,
        ),
      StatusTone.danger => (
          AppColors.dangerDark,
          AppColors.dangerSurface,
          AppColors.danger,
        ),
      StatusTone.neutral => (
          AppColors.textSecondary,
          AppColors.background,
          AppColors.border,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
