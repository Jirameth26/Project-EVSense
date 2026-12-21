import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/utils/number_format_utils.dart';
import 'package:evsense/core/utils/trip_validators.dart';
import 'package:evsense/features/trip_logger/application/end_trip_preferences_service.dart';

void main() {
  group('NumberFormatUtils', () {
    test('strips trailing .0 on whole numbers and adds thousands separators', () {
      expect(NumberFormatUtils.formatSoc(80.0), '80%');
      expect(NumberFormatUtils.formatSoc(80.5), '80.5%');
      expect(NumberFormatUtils.formatOdo(10000.0), '10,000 กม.');
      expect(NumberFormatUtils.formatOdo(12450.5), '12,450.5 กม.');
      expect(NumberFormatUtils.formatPlain(8020.0), '8020');
      expect(NumberFormatUtils.formatPlain(8020.5), '8020.5');
    });
  });

  group('Driver.uiLabel', () {
    test('falls back to driverId when unset or legacy default, shows nickname otherwise', () {
      const legacy = Driver(
        driverId: 'D01',
        displayName: 'D01 (ผู้ขับหลัก)',
        createdAtUtc: '2026-12-21T00:00:00Z',
      );
      expect(legacy.uiLabel, 'D01');
      expect(legacy.hasCustomNickname, isFalse);

      const nicknamed = Driver(
        driverId: 'D01',
        displayName: 'พ่อ',
        createdAtUtc: '2026-12-21T00:00:00Z',
      );
      expect(nicknamed.uiLabel, 'พ่อ');
      expect(nicknamed.hasCustomNickname, isTrue);
    });
  });

  group('EndTripPreferencesService', () {
    test('returns defaults on first run and persists driveMode, acSetting, passengers only', () async {
      SharedPreferences.setMockInitialValues({});
      const service = EndTripPreferencesService();

      final initial = await service.load();
      expect(initial.driveMode, 'ECO');
      expect(initial.acSetting, 'NORMAL');
      expect(initial.passengers, 3);

      await service.save(
        const EndTripChipPrefs(
          driveMode: 'SPORT',
          acSetting: 'COLD',
          passengers: 5,
        ),
      );

      final restored = await service.load();
      expect(restored.driveMode, 'SPORT');
      expect(restored.acSetting, 'COLD');
      expect(restored.passengers, 5);
    });
  });

  group('TripValidators field validation', () {
    test('validateSoc rejects empty, non-numeric, < 0, and > 100', () {
      expect(TripValidators.validateSoc(''), isNotNull);
      expect(TripValidators.validateSoc('abc'), isNotNull);
      expect(TripValidators.validateSoc('-1'), isNotNull);
      expect(TripValidators.validateSoc('100.1'), isNotNull);

      expect(TripValidators.validateSoc('0'), isNull);
      expect(TripValidators.validateSoc('82.5'), isNull);
      expect(TripValidators.validateSoc('100'), isNull);
    });

    test('validateStartOdometer rejects empty and <= 0', () {
      expect(TripValidators.validateStartOdometer(''), isNotNull);
      expect(TripValidators.validateStartOdometer('0'), isNotNull);
      expect(TripValidators.validateStartOdometer('-50'), isNotNull);

      expect(TripValidators.validateStartOdometer('12450'), isNull);
      expect(TripValidators.validateStartOdometer('12,450.5'), isNull);
    });

    test('validateEndOdometer blocks endOdo <= startOdo', () {
      expect(
        TripValidators.validateEndOdometer('12450', startOdoKm: 12450),
        isNotNull,
      );
      expect(
        TripValidators.validateEndOdometer('12440', startOdoKm: 12450),
        isNotNull,
      );
      expect(
        TripValidators.validateEndOdometer('12475.5', startOdoKm: 12450),
        isNull,
      );
    });

    test('validateDashKwh100km allows empty and rejects out-of-range values', () {
      expect(TripValidators.validateDashKwh100km(''), isNull);
      expect(TripValidators.validateDashKwh100km('0'), isNotNull);
      expect(TripValidators.validateDashKwh100km('150'), isNotNull);
      expect(TripValidators.validateDashKwh100km('13.8'), isNull);
    });
  });

  group('TripValidators.evaluateEndTrip', () {
    test('computes VALID trip calc_kwh_100km using odo_distance_km', () {
      final result = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 70,
        startOdoKm: 12450,
        endOdoKm: 12475,
        batteryKwh: 50.6,
        pointCount: 1800,
        noFixCount: 10,
        hasGpsGapOver60Sec: false,
      );

      expect(result.odoDistanceKm, closeTo(25.0, 1e-6));
      expect(result.deltaSoc, closeTo(10.0, 1e-6));
      expect(result.calcKwh100km, closeTo(20.24, 1e-6));
      expect(result.isChargedMidTrip, isFalse);
      expect(result.qualityFlag, 'VALID');
      expect(result.softWarnings, isEmpty);
    });

    test('CHARGED_MID_TRIP sets calc_kwh_100km to null (never negative)', () {
      final result = TripValidators.evaluateEndTrip(
        startSoc: 60,
        endSoc: 85,
        startOdoKm: 12450,
        endOdoKm: 12480,
        batteryKwh: 50.6,
        pointCount: 1500,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
      );

      expect(result.isChargedMidTrip, isTrue);
      expect(result.calcKwh100km, isNull);
      expect(result.qualityFlag, 'CHARGED_MID_TRIP');
    });

    test('assigns SHORT_TRIP when odo distance < 15 km or SoC unchanged', () {
      final shortByDistance = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 76,
        startOdoKm: 1000,
        endOdoKm: 1012,
        batteryKwh: 50.6,
        pointCount: 600,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
      );
      expect(shortByDistance.qualityFlag, 'SHORT_TRIP');

      final shortByZeroDeltaSoc = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 80,
        startOdoKm: 1000,
        endOdoKm: 1020,
        batteryKwh: 50.6,
        pointCount: 1200,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
      );
      expect(shortByZeroDeltaSoc.qualityFlag, 'SHORT_TRIP');
    });

    test('combines multiple quality flags with commas', () {
      final combined = TripValidators.evaluateEndTrip(
        startSoc: 70,
        endSoc: 75,
        startOdoKm: 1000,
        endOdoKm: 1010,
        batteryKwh: 50.6,
        pointCount: 100,
        noFixCount: 15, // 15% > 10%
        hasGpsGapOver60Sec: true,
      );

      expect(combined.calcKwh100km, isNull);
      expect(combined.qualityFlag, 'CHARGED_MID_TRIP,SHORT_TRIP,GPS_GAP');
    });

    test('ODO_GPS_MISMATCH passes normal trips and flags large discrepancies', () {
      // 20 km odo vs 16 km GPS: |20 - 16| = 4 <= max(5, 7) -> VALID
      final normal = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 74,
        startOdoKm: 10000,
        endOdoKm: 10020,
        batteryKwh: 50.6,
        pointCount: 1200,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
        gpsDistanceKm: 16.0,
      );
      expect(normal.isOdoGpsMismatch, isFalse);
      expect(normal.qualityFlag, 'VALID');
      expect(normal.requiresSoftWarningDialog, isFalse);

      // 90,001 km typo vs 0 km GPS -> ODO_GPS_MISMATCH
      final hugeTypo = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 75,
        startOdoKm: 10000,
        endOdoKm: 100001,
        batteryKwh: 50.6,
        pointCount: 1200,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
        gpsDistanceKm: 0.0,
      );
      expect(hugeTypo.isOdoGpsMismatch, isTrue);
      expect(hugeTypo.qualityFlag, 'ODO_GPS_MISMATCH');
      expect(hugeTypo.requiresSoftWarningDialog, isTrue);

      // 35 km odo vs 20 km GPS: |35 - 20| = 15 > max(5, 12.25) -> ODO_GPS_MISMATCH
      final moderateMismatch = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 70,
        startOdoKm: 10000,
        endOdoKm: 10035,
        batteryKwh: 50.6,
        pointCount: 1800,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
        gpsDistanceKm: 20.0,
      );
      expect(moderateMismatch.isOdoGpsMismatch, isTrue);
      expect(moderateMismatch.qualityFlag, 'ODO_GPS_MISMATCH');
    });

    test('LOW_GPS_POINTS flags pointCount < 60 and preserves priority ordering', () {
      final lowPoints = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 75,
        startOdoKm: 10000,
        endOdoKm: 10020,
        batteryKwh: 50.6,
        pointCount: 59,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
        gpsDistanceKm: 19.5,
      );
      expect(lowPoints.isLowGpsPoints, isTrue);
      expect(lowPoints.qualityFlag, 'LOW_GPS_POINTS');
      expect(lowPoints.requiresSoftWarningDialog, isTrue);

      final atThreshold = TripValidators.evaluateEndTrip(
        startSoc: 80,
        endSoc: 75,
        startOdoKm: 10000,
        endOdoKm: 10020,
        batteryKwh: 50.6,
        pointCount: 60,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
        gpsDistanceKm: 19.5,
      );
      expect(atThreshold.isLowGpsPoints, isFalse);
      expect(atThreshold.qualityFlag, 'VALID');

      // Priority order: CHARGED_MID_TRIP -> ODO_GPS_MISMATCH -> SHORT_TRIP -> GPS_GAP -> LOW_GPS_POINTS
      final allFlags = TripValidators.evaluateEndTrip(
        startSoc: 70,
        endSoc: 80,
        startOdoKm: 10000,
        endOdoKm: 10010, // 10 km (< 15 -> SHORT_TRIP, >= 5 vs 0 GPS -> ODO_GPS_MISMATCH)
        batteryKwh: 50.6,
        pointCount: 30, // < 60 -> LOW_GPS_POINTS
        noFixCount: 10, // 33% > 10% -> GPS_GAP
        hasGpsGapOver60Sec: true,
        gpsDistanceKm: 0.0,
      );
      expect(allFlags.calcKwh100km, isNull);
      expect(
        allFlags.qualityFlag,
        'CHARGED_MID_TRIP,ODO_GPS_MISMATCH,SHORT_TRIP,GPS_GAP,LOW_GPS_POINTS',
      );
    });
  });
}
