import 'package:material_ui/material_ui.dart';

/// EVSense Logger v1.0.2 — "Clean EV Health" design tokens (HCI focused).
abstract final class AppColors {
  static const Color background = Color(0xFFF5F5F5); // Pure neutral light gray scaffold
  static const Color surface = Color(0xFFFFFFFF); // Cards
  static const Color border = Color(0xFFE2E8F0); // Slate 200 (hairline only)

  static const Color textPrimary = Color(0xFF0F172A); // Deep Slate
  static const Color textSecondary = Color(0xFF64748B); // Muted Slate 500

  static const Color primary = Color(0xFF059669); // Deep Emerald (unified accent)
  /// Primary CTA button background (Deep Emerald).
  static const Color primaryButton = Color(0xFF059669);
  static const Color primaryDark = Color(0xFF059669); // Deep Emerald (text)
  static const Color secondary = Color(0xFF0284C7); // Sky 600 (info)
  static const Color warning = Color(0xFFF59E0B); // Amber 500
  static const Color warningDark = Color(0xFFB45309); // Amber 700 (text)
  static const Color danger = Color(0xFFEF4444); // Rose / Red 500
  static const Color dangerDark = Color(0xFFB91C1C); // Red 700 (text)

  static const Color primarySurface = Color(0xFFECFDF5); // Emerald 50
  static const Color secondarySurface = Color(0xFFF0F9FF); // Sky 50
  static const Color warningSurface = Color(0xFFFFFBEB); // Amber 50
  static const Color dangerSurface = Color(0xFFFEF2F2); // Red 50

  /// Dark summary surface (End-Trip metric card / Stop CTA).
  static const Color slate = Color(0xFF0F172A);

  /// Card radius (spec: 18–20 px) and soft shadow.
  static const double cardRadius = 20;
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x140F172A), blurRadius: 14, offset: Offset(0, 4)),
  ];
}
