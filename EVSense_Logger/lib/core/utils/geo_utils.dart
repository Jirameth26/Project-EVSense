import 'dart:math' as math;

import 'package:evsense/core/database/models/telemetry_point.dart';

/// GPS provider status values stored in `telemetry_points.gps_provider_status`.
abstract final class GpsProviderStatus {
  static const String ok = 'OK';
  static const String lowAccuracy = 'LOW_ACCURACY';
  static const String noFix = 'NO_FIX';
}

/// Pure-Dart geospatial helpers for raw telemetry classification & distance.
abstract final class GeoUtils {
  static const double lowAccuracyThresholdMeters = 20.0;
  static const double maxDistanceAccuracyMeters = 65.0;
  static const double maxPlausibleSpeedMs = 70.0; // ~252 km/h
  static const double movingSpeedThresholdMs = 0.5; // ~1.8 km/h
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
    double? speedMs,
  }) {
    if (accuracyM != null && accuracyM > maxDistanceAccuracyMeters) {
      return false;
    }
    final isClearlyMoving =
        speedMs != null && speedMs >= movingSpeedThresholdMs;
    final minDeltaMeters = isClearlyMoving ? 0.5 : 1.0;
    if (deltaMeters < minDeltaMeters) return false;
    final safeSeconds = elapsedDeltaSec <= 0 ? 1 : elapsedDeltaSec;
    return deltaMeters <= maxPlausibleSpeedMs * safeSeconds;
  }

  /// Returns true when a step exceeds the plausible speed cap and should be
  /// treated as a GPS teleport spike (resetting the anchor without adding it).
  static bool isTeleportSpike({
    required double deltaMeters,
    int elapsedDeltaSec = 1,
  }) {
    final safeSeconds = elapsedDeltaSec <= 0 ? 1 : elapsedDeltaSec;
    return deltaMeters > maxPlausibleSpeedMs * safeSeconds;
  }

  /// Recomputes authoritative total GPS distance (in km) from persisted
  /// chronological [TelemetryPoint] rows.
  ///
  /// Uses an anchor-preserving algorithm:
  /// - Stationary jitter (`< minDeltaMeters`) does NOT advance the anchor,
  ///   so slow traffic crawl accumulates accurately once the vehicle leaves the
  ///   jitter radius while parked vehicles incur zero drift.
  /// - Duplicate cached coordinates do NOT reset `lastAnchorMs`, so real time
  ///   gaps (`dt`) between distinct fixes are respected.
  static double computeTotalDistanceKm(List<TelemetryPoint> points) {
    if (points.length < 2) return 0.0;

    var totalMeters = 0.0;
    double? anchorLat;
    double? anchorLon;
    int? anchorMs;

    for (final pt in points) {
      final lat = pt.lat;
      final lon = pt.lon;
      if (lat == null || lon == null) continue;
      if (pt.accuracyM != null && pt.accuracyM! > maxDistanceAccuracyMeters) {
        continue;
      }

      if (anchorLat == null || anchorLon == null || anchorMs == null) {
        anchorLat = lat;
        anchorLon = lon;
        anchorMs = pt.timestampUtcMs;
        continue;
      }

      // Skip identical cached coordinates without advancing anchorMs.
      if (lat == anchorLat && lon == anchorLon) continue;

      final deltaMeters = haversineDistanceMeters(
        lat1: anchorLat,
        lon1: anchorLon,
        lat2: lat,
        lon2: lon,
      );
      final deltaSec = math.max(1, (pt.timestampUtcMs - anchorMs) ~/ 1000);

      if (isTeleportSpike(
        deltaMeters: deltaMeters,
        elapsedDeltaSec: deltaSec,
      )) {
        // Re-anchor after a teleport spike without accumulating bogus distance.
        anchorLat = lat;
        anchorLon = lon;
        anchorMs = pt.timestampUtcMs;
        continue;
      }

      if (shouldAccumulateDistance(
        accuracyM: pt.accuracyM,
        deltaMeters: deltaMeters,
        elapsedDeltaSec: deltaSec,
        speedMs: pt.speedMs,
      )) {
        totalMeters += deltaMeters;
        anchorLat = lat;
        anchorLon = lon;
        anchorMs = pt.timestampUtcMs;
      }
      // Otherwise (small jitter while stationary or slow crawl): keep anchor
      // so real slow movement accumulates once it exceeds the threshold.
    }

    return totalMeters / 1000.0;
  }

  static double _toRadians(double degrees) => degrees * (math.pi / 180.0);
}
