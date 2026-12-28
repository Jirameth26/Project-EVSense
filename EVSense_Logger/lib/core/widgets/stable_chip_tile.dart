import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';

/// Zero-jitter selectable chip tile with identical padding, border width, and
/// fontWeight in both selected and unselected states (no checkmark shift).
///
/// Designed to match Phase 2 chip ergonomics on 360dp devices like RMX2103.
class StableChipTile extends StatelessWidget {
  const StableChipTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.selectedBg = AppColors.primarySurface,
    this.selectedFg = AppColors.primaryButton,
    this.selectedBorder = AppColors.primaryButton,
    this.expandWidth = true,
    this.compactHorizontalPadding = false,
    this.minHeight = 46,
    this.fontSize = 13.5,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color selectedBg;
  final Color selectedFg;
  final Color selectedBorder;
  final bool expandWidth;
  final bool compactHorizontalPadding;
  final double minHeight;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final bgColor = selected ? selectedBg : AppColors.surface;
    final borderColor = selected ? selectedBorder : AppColors.border;
    final textColor = selected ? selectedFg : AppColors.textPrimary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: borderColor, width: 1.6),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Container(
              width: expandWidth ? double.infinity : null,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal: compactHorizontalPadding ? 6 : 12,
                vertical: 9,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
