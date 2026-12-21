import 'dart:math' as math;

import 'package:evsense/core/utils/number_format_utils.dart';

/// Pure validation, calculation, and quality-flag evaluation logic for
/// EVSense Logger v1 Pre-Trip and End-Trip forms.
abstract final class TripValidators {
  static const double shortTripDistanceThresholdKm = 15.0;
  static const double gpsNoFixRatioThreshold = 0.10;
  static const double odoGpsMismatchMinOdoKm = 5.0;
  static const double odoGpsMismatchMinDiffKm = 5.0;
  static const double odoGpsMismatchRatioThreshold = 0.35;
  static const int lowGpsPointsThreshold = 60;

  /// Parses a numeric string entered on mobile keyboards (ignores commas/spaces).
  static double? parseNumber(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  /// Validates battery State of Charge (`0 <= soc <= 100`).
  static String? validateSoc(
    String? raw, {
    String fieldLabel = '% แบตเตอรี่',
  }) {
    if (raw == null || raw.trim().isEmpty) {
      return 'กรุณากรอก$fieldLabel';
    }
    final value = parseNumber(raw);
    if (value == null || !value.isFinite) {
      return 'กรุณากรอกตัวเลขที่ถูกต้องสำหรับ$fieldLabel';
    }
    if (value < 0 || value > 100) {
      return '$fieldLabelต้องอยู่ระหว่าง 0–100%';
    }
    return null;
  }

  /// Validates starting odometer reading (`> 0`).
  static String? validateStartOdometer(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return 'กรุณากรอกเลขไมล์เริ่มต้น';
    }
    final value = parseNumber(raw);
    if (value == null || !value.isFinite) {
      return 'กรุณากรอกเลขไมล์เริ่มต้นเป็นตัวเลข';
    }
    if (value <= 0) {
      return 'เลขไมล์เริ่มต้นต้องมากกว่า 0 กม.';
    }
    return null;
  }

  /// Validates ending odometer reading (`> startOdoKm`).
  ///
  /// Hard Error per spec Section 3.2 Module 5: `end_odo_km <= start_odo_km`
  /// blocks normal saving.
  static String? validateEndOdometer(
    String? raw, {
    required double startOdoKm,
  }) {
    if (raw == null || raw.trim().isEmpty) {
      return 'กรุณากรอกเลขไมล์ปลายทาง';
    }
    final value = parseNumber(raw);
    if (value == null || !value.isFinite) {
      return 'กรุณากรอกเลขไมล์ปลายทางเป็นตัวเลข';
    }
    if (value <= 0) {
      return 'เลขไมล์ปลายทางต้องมากกว่า 0 กม.';
    }
    if (value <= startOdoKm) {
      return 'เลขไมล์ปลายทางต้องมากกว่าเลขไมล์เริ่มต้น (${startOdoKm.toStringAsFixed(1)} กม.)';
    }
    return null;
  }

  /// Validates optional dashboard consumption (`kWh/100km`).
  static String? validateDashKwh100km(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final value = parseNumber(raw);
    if (value == null || !value.isFinite) {
      return 'กรุณากรอกอัตราสิ้นเปลืองเป็นตัวเลข';
    }
    if (value <= 0 || value > 100) {
      return 'อัตราสิ้นเปลืองหน้าจอรถควรอยู่ระหว่าง 0.1–100 kWh/100km';
    }
    return null;
  }

  /// Evaluates End-Trip calculations, hard errors, soft warnings, and automatic
  /// `quality_flag` values according to `docs/EVSense_Logger_v1.md`.
  ///
  /// Flag evaluation order:
  /// 1. `CHARGED_MID_TRIP` (`end_soc > start_soc`, `calc_kwh_100km = null`)
  /// 2. `ODO_GPS_MISMATCH` (`odo >= 5 km` and `|odo - gps| > max(5, 0.35 * odo)`)
  /// 3. `SHORT_TRIP`, `GPS_GAP`
  /// 4. `LOW_GPS_POINTS` (`pointCount < 60`)
  /// 5. `VALID` (when no flags apply)
  static TripEvaluation evaluateEndTrip({
    required double startSoc,
    required double endSoc,
    required double startOdoKm,
    required double endOdoKm,
    required double batteryKwh,
    required int pointCount,
    required int noFixCount,
    required bool hasGpsGapOver60Sec,
    double? gpsDistanceKm,
  }) {
    final odoDistanceKm = endOdoKm - startOdoKm;
    final deltaSoc = startSoc - endSoc;
    final isChargedMidTrip = endSoc > startSoc;

    // Hard Rule 9:
    // - Use odo_distance_km for calc_kwh_100km.
    // - If CHARGED_MID_TRIP (end_soc > start_soc), calc_kwh_100km = NULL (never negative).
    final double? calcKwh100km = (!isChargedMidTrip && odoDistanceKm > 0)
        ? ((startSoc - endSoc) * batteryKwh) / odoDistanceKm
        : null;

    final isOdoGpsMismatch = gpsDistanceKm != null &&
        odoDistanceKm >= odoGpsMismatchMinOdoKm &&
        (odoDistanceKm - gpsDistanceKm).abs() >
            math.max(
              odoGpsMismatchMinDiffKm,
              odoGpsMismatchRatioThreshold * odoDistanceKm,
            );
    final isShortTrip =
        odoDistanceKm < shortTripDistanceThresholdKm || startSoc == endSoc;
    final noFixRatio = pointCount > 0 ? noFixCount / pointCount : 0.0;
    final hasGpsGap =
        hasGpsGapOver60Sec || noFixRatio > gpsNoFixRatioThreshold;
    final isLowGpsPoints = pointCount < lowGpsPointsThreshold;

    final flags = <String>[];
    if (isChargedMidTrip) flags.add('CHARGED_MID_TRIP');
    if (isOdoGpsMismatch) flags.add('ODO_GPS_MISMATCH');
    if (isShortTrip) flags.add('SHORT_TRIP');
    if (hasGpsGap) flags.add('GPS_GAP');
    if (isLowGpsPoints) flags.add('LOW_GPS_POINTS');

    final qualityFlag = flags.isEmpty ? 'VALID' : flags.join(',');

    final warnings = <String>[];
    if (isChargedMidTrip) {
      warnings.add(
        '% แบตปลายทาง (${NumberFormatUtils.formatSoc(endSoc)}) มากกว่าตอนเริ่ม (${NumberFormatUtils.formatSoc(startSoc)}) '
        'หากมีการแวะชาร์จกลางทาง สามารถเลือกบันทึกเป็น CHARGED_MID_TRIP ได้',
      );
    }
    if (isOdoGpsMismatch) {
      warnings.add(
        'ระยะทางจากเลขไมล์ (${NumberFormatUtils.formatOdo(odoDistanceKm)}) '
        'ต่างจากระยะ GPS (${NumberFormatUtils.formatCompact(gpsDistanceKm, maxDecimals: 1)} กม.) มากผิดปกติ '
        '(จะติดป้าย ODO_GPS_MISMATCH)',
      );
    }
    if (odoDistanceKm > 0 && odoDistanceKm < shortTripDistanceThresholdKm) {
      warnings.add(
        'ระยะทาง ${NumberFormatUtils.formatOdo(odoDistanceKm)} สั้นกว่าเกณฑ์แนะนำ 15 กม. (จะติดป้าย SHORT_TRIP)',
      );
    } else if (startSoc == endSoc) {
      warnings.add(
        '% แบตไม่เปลี่ยนแปลงระหว่างทริป (จะติดป้าย SHORT_TRIP)',
      );
    }
    if (hasGpsGap) {
      warnings.add(
        'ตรวจพบสัญญาณ GPS ขาดหายต่อเนื่องเกิน 60 วินาที หรือจุด NO_FIX เกิน 10% (จะติดป้าย GPS_GAP)',
      );
    }
    if (isLowGpsPoints) {
      warnings.add(
        'จำนวนจุด GPS มีเพียง $pointCount จุด (น้อยกว่า $lowGpsPointsThreshold จุด) (จะติดป้าย LOW_GPS_POINTS)',
      );
    }

    return TripEvaluation(
      odoDistanceKm: odoDistanceKm,
      deltaSoc: deltaSoc,
      calcKwh100km: calcKwh100km,
      isChargedMidTrip: isChargedMidTrip,
      isOdoGpsMismatch: isOdoGpsMismatch,
      isShortTrip: isShortTrip,
      hasGpsGap: hasGpsGap,
      isLowGpsPoints: isLowGpsPoints,
      gpsDistanceKm: gpsDistanceKm,
      pointCount: pointCount,
      qualityFlags: flags,
      qualityFlag: qualityFlag,
      softWarnings: warnings,
    );
  }
}

class TripEvaluation {
  const TripEvaluation({
    required this.odoDistanceKm,
    required this.deltaSoc,
    required this.calcKwh100km,
    required this.isChargedMidTrip,
    this.isOdoGpsMismatch = false,
    required this.isShortTrip,
    required this.hasGpsGap,
    this.isLowGpsPoints = false,
    this.gpsDistanceKm,
    this.pointCount = 0,
    required this.qualityFlags,
    required this.qualityFlag,
    required this.softWarnings,
  });

  final double odoDistanceKm;
  final double deltaSoc;
  final double? calcKwh100km;
  final bool isChargedMidTrip;
  final bool isOdoGpsMismatch;
  final bool isShortTrip;
  final bool hasGpsGap;
  final bool isLowGpsPoints;
  final double? gpsDistanceKm;
  final int pointCount;
  final List<String> qualityFlags;
  final String qualityFlag;
  final List<String> softWarnings;

  /// True when a soft-warning confirmation dialog should prompt the driver
  /// before saving (warns without blocking).
  bool get requiresSoftWarningDialog => isOdoGpsMismatch || isLowGpsPoints;
}
