/// Responsive breakpoints defined in Section 6.3.
/// Never use flutter_screenutil; rely on LayoutBuilder, SafeArea,
/// SingleChildScrollView, Wrap, and ConstrainedBox.
abstract final class AppBreakpoints {
  /// Compact phones: width < 360 dp
  static const double compactMax = 360.0;

  /// Standard phones: 360 dp <= width < 600 dp
  static const double standardMax = 600.0;

  /// Max centered content width on Expanded / Landscape screens
  static const double expandedContentMaxWidth = 640.0;

  static bool isCompact(double width) => width < compactMax;
  static bool isExpanded(double width) => width >= standardMax;

  static double horizontalPadding(double width) =>
      isCompact(width) ? 12.0 : 16.0;
}
