import 'package:intl/intl.dart';

/// Human-friendly number formatting utilities for EVSense Logger UI.
///
/// Strips trailing `.0` on whole numbers and inserts thousands separators
/// (e.g., `10000.0` -> `10,000`, `80.0` -> `80`, `80.5` -> `80.5`).
abstract final class NumberFormatUtils {
  static final NumberFormat _wholeFormat = NumberFormat('#,##0');
  static final NumberFormat _oneDecimalFormat = NumberFormat('#,##0.#');
  static final NumberFormat _twoDecimalFormat = NumberFormat('#,##0.##');

  static String formatCompact(double value, {int maxDecimals = 1}) {
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return _wholeFormat.format(value.round());
    }
    if (maxDecimals >= 2) {
      return _twoDecimalFormat.format(value);
    }
    return _oneDecimalFormat.format(value);
  }

  /// Formats a number without thousands separators and without trailing `.0`
  /// on whole numbers, e.g. `8020.0` -> `8020`, `8020.5` -> `8020.5`.
  /// Useful for text input hints like `"เช่น 8020"`.
  static String formatPlain(double value) {
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return value.round().toString();
    }
    return value
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
  }

  /// Formats battery SoC cleanly, e.g. `80%` or `80.5%`.
  static String formatSoc(double soc) => '${formatCompact(soc)}%';

  /// Formats odometer / distance in km cleanly, e.g. `10,000 กม.` or `12,450.5 กม.`.
  static String formatOdo(double km) => '${formatCompact(km)} กม.';
}
