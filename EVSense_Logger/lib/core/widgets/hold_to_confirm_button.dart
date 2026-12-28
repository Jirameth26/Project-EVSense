import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';

/// A vibration-safe hold-to-confirm button (default 2 seconds) with a live
/// horizontal progress fill. Designed to prevent accidental Stop/Abort taps
/// while driving on uneven roads.
class HoldToConfirmButton extends StatefulWidget {
  const HoldToConfirmButton({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.holdDuration = const Duration(seconds: 2),
    this.icon,
    this.subtitle = 'Hold for 2s to confirm',
    this.backgroundColor = AppColors.danger,
    this.foregroundColor = Colors.white,
    this.progressColor,
    this.outlined = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onConfirmed;
  final Duration holdDuration;
  final IconData? icon;
  final String subtitle;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? progressColor;
  final bool outlined;
  final bool enabled;

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isHolding = false;
  bool _hasTriggered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.holdDuration,
    )..addStatusListener(_handleStatusChanged);
  }

  @override
  void didUpdateWidget(covariant HoldToConfirmButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.holdDuration != widget.holdDuration) {
      _controller.duration = widget.holdDuration;
    }
    if (!widget.enabled && _isHolding) {
      _cancelHold();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_hasTriggered) {
      _hasTriggered = true;
      _isHolding = false;
      HapticFeedback.heavyImpact();
      widget.onConfirmed();
      if (mounted) {
        _controller.reset();
        setState(() {});
      }
    }
  }

  void _startHold() {
    if (!widget.enabled) return;
    _hasTriggered = false;
    setState(() => _isHolding = true);
    HapticFeedback.selectionClick();
    _controller.forward(from: 0.0);
  }

  void _cancelHold() {
    if (!_isHolding && _controller.value == 0) return;
    setState(() => _isHolding = false);
    if (!_hasTriggered) {
      _controller.stop();
      _controller.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBg = widget.outlined
        ? AppColors.dangerSurface
        : (widget.enabled
              ? widget.backgroundColor
              : widget.backgroundColor.withValues(alpha: 0.45));
    final effectiveFg = widget.outlined
        ? (widget.enabled ? widget.backgroundColor : AppColors.textSecondary)
        : widget.foregroundColor;
    final effectiveProgress =
        widget.progressColor ??
        (widget.outlined
            ? widget.backgroundColor.withValues(alpha: 0.16)
            : Colors.black.withValues(alpha: 0.24));

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: '${widget.label} (${widget.subtitle})',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => _startHold() : null,
        onTapUp: widget.enabled ? (_) => _cancelHold() : null,
        onTapCancel: widget.enabled ? _cancelHold : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final progress = _controller.value;
                return Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: effectiveBg,
                    borderRadius: BorderRadius.circular(16),
                    border: widget.outlined
                        ? Border.all(
                            color: widget.enabled
                                ? const Color(0xFFFCA5A5)
                                : AppColors.border,
                            width: 1.4,
                          )
                        : null,
                  ),
                  child: Stack(
                    children: [
                      if (progress > 0)
                        Positioned.fill(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: progress.clamp(0.0, 1.0),
                            child: ColoredBox(color: effectiveProgress),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (widget.icon != null) ...[
                                  Icon(widget.icon, color: effectiveFg),
                                  const SizedBox(width: 8),
                                ],
                                Flexible(
                                  child: Text(
                                    widget.label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: effectiveFg,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _isHolding
                                  ? 'Confirming... ${(progress * 100).round()}%'
                                  : widget.subtitle,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: effectiveFg.withValues(alpha: 0.88),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
