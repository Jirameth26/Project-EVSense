import 'dart:math' as math;

/// GPS provider status values stored in `telemetry_points.gps_provider_status`.
abstract final class GpsProviderStatus {
  static const String ok = 'OK';
  static const String lowAccuracy = 'LOW_ACCURACY';
  static const String noFix = 'NO_FIX';
}

/// Pure-Dart geospatial helpers for raw telemetry classification & distance.
abstract final class GeoUtils {
  static const double lowAccuracyThresholdMeters = 20.0;
  static const double earthRadiusMeters = 6371000.0;

  /// Classifies a GPS fix without ever dropping low-accuracy points (Hard Rule 5).
  static String classifyGpsStatus({
    required bool hasFix,
    double? accuracyM,
  }) {
    if (!hasFix) return GpsProviderStatus.noFix;
    if (accuracyM == null || accuracyM > lowAccuracyThresholdMeters) {
      return GpsProviderStatus.lowAccuracy;
    }
    return GpsProviderStatus.ok;
  }

  /// Great-circle distance in meters using the Haversine formula.
  static double haversineDistanceMeters({
    required double lat1,
    required double lon1,
    required double lat2,
    required double lon2,
  }) {
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final rLat1 = _toRadians(lat1);
    final rLat2 = _toRadians(lat2);

    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rLat1) * math.cos(rLat2) * math.pow(math.sin(dLon / 2), 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  /// Guards live `gps_distance_km` accumulation against stationary jitter or
  /// impossible GPS teleports while still preserving every raw point in SQLite.
  static bool shouldAccumulateDistance({
    required double? accuracyM,
    required double deltaMeters,
    int elapsedDeltaSec = 1,
  }) {
    if (deltaMeters < 1.0) return false;
    if (accuracyM != null && accuracyM > 50.0) return false;
    final safeSeconds = elapsedDeltaSec <= 0 ? 1 : elapsedDeltaSec;
    // Cap at 70 m/s (~252 km/h) per second to filter single-tick GPS jumps.
    return deltaMeters <= 70.0 * safeSeconds;
  }

  static double _toRadians(double degrees) => degrees * (math.pi / 180.0);
}
