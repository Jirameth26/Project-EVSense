import 'package:sqflite/sqflite.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/models/telemetry_point.dart';
import 'package:evsense/core/utils/geo_utils.dart';

class TripTelemetrySummary {
  const TripTelemetrySummary({
    required this.pointCount,
    required this.noFixCount,
    required this.lastElapsedSec,
    required this.lastTimestampUtcMs,
    this.lastLat,
    this.lastLon,
  });

  final int pointCount;
  final int noFixCount;
  final int lastElapsedSec;
  final int? lastTimestampUtcMs;
  final double? lastLat;
  final double? lastLon;
}

class TripTelemetryDetailedStats {
  const TripTelemetryDetailedStats({
    required this.pointCount,
    required this.okCount,
    required this.lowAccuracyCount,
    required this.noFixCount,
    required this.accelAvailableCount,
    required this.hasGpsGapOver60Sec,
  });

  final int pointCount;
  final int okCount;
  final int lowAccuracyCount;
  final int noFixCount;
  final int accelAvailableCount;
  final bool hasGpsGapOver60Sec;

  bool get hasAccelerometerData => accelAvailableCount > 0;
}

class TelemetryRepository {
  TelemetryRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  /// Inserts a batch of telemetry points inside a single SQLite transaction.
  ///
  /// Per Hard Rule 4, points are buffered at 1 Hz and flushed in batches every
  /// 5 seconds rather than opening a transaction every second.
  Future<int> insertBatch(List<TelemetryPoint> points) async {
    if (points.isEmpty) return 0;

    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final point in points) {
        batch.insert(
          'telemetry_points',
          point.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    return points.length;
  }

  Future<List<TelemetryPoint>> getByTripId(String tripId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'telemetry_points',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc_ms ASC',
    );
    return rows.map(TelemetryPoint.fromMap).toList();
  }

  /// Recomputes authoritative total GPS distance (km) directly from all
  /// persisted `telemetry_points` of [tripId].
  ///
  /// Acts as the Single Source of Truth so OS foreground-service restarts
  /// while the screen is off can never reset `trips.gps_distance_km` to 0.
  Future<double> computeGpsDistanceKm(String tripId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'telemetry_points',
      columns: [
        'trip_id',
        'timestamp_utc_ms',
        'elapsed_sec',
        'lat',
        'lon',
        'speed_ms',
        'accuracy_m',
      ],
      where: 'trip_id = ? AND lat IS NOT NULL AND lon IS NOT NULL',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc_ms ASC',
    );
    if (rows.length < 2) return 0.0;
    final points = rows.map(TelemetryPoint.fromMap).toList();
    return GeoUtils.computeTotalDistanceKm(points);
  }

  Future<int> countByTripId(String tripId) async {
    final db = await _dbHelper.database;
    final count = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM telemetry_points WHERE trip_id = ?;',
        [tripId],
      ),
    );
    return count ?? 0;
  }

  Future<TelemetryPoint?> getLastPoint(String tripId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'telemetry_points',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc_ms DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TelemetryPoint.fromMap(rows.first);
  }

  Future<TelemetryPoint?> getLastValidGpsPoint(String tripId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'telemetry_points',
      where: 'trip_id = ? AND lat IS NOT NULL AND lon IS NOT NULL',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc_ms DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TelemetryPoint.fromMap(rows.first);
  }

  Future<TripTelemetrySummary> getSummary(String tripId) async {
    final db = await _dbHelper.database;
    final aggRows = await db.rawQuery(
      '''
      SELECT
        COUNT(*) AS point_count,
        SUM(CASE WHEN gps_provider_status = 'NO_FIX' THEN 1 ELSE 0 END) AS no_fix_count,
        MAX(elapsed_sec) AS max_elapsed_sec,
        MAX(timestamp_utc_ms) AS max_timestamp_utc_ms
      FROM telemetry_points
      WHERE trip_id = ?;
      ''',
      [tripId],
    );

    final agg = aggRows.first;
    final lastValidGps = await getLastValidGpsPoint(tripId);

    return TripTelemetrySummary(
      pointCount: (agg['point_count'] as num?)?.toInt() ?? 0,
      noFixCount: (agg['no_fix_count'] as num?)?.toInt() ?? 0,
      lastElapsedSec: (agg['max_elapsed_sec'] as num?)?.toInt() ?? 0,
      lastTimestampUtcMs: (agg['max_timestamp_utc_ms'] as num?)?.toInt(),
      lastLat: lastValidGps?.lat,
      lastLon: lastValidGps?.lon,
    );
  }

  /// Checks whether the trip had a continuous GPS signal loss (missing fix or
  /// timestamp gap) longer than [thresholdSec] seconds.
  ///
  /// Used during End-Trip evaluation to auto-assign the `GPS_GAP` quality flag
  /// without modifying the SQLite schema.
  Future<bool> hasGpsGapOverSeconds(
    String tripId, {
    int thresholdSec = 60,
  }) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'telemetry_points',
      columns: ['timestamp_utc_ms', 'gps_provider_status'],
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'timestamp_utc_ms ASC',
    );
    if (rows.length < 2) return false;

    final thresholdMs = thresholdSec * 1000;
    int? lastGoodFixMs;
    int? firstNoFixMs;

    for (final row in rows) {
      final ts = (row['timestamp_utc_ms'] as num).toInt();
      final status = row['gps_provider_status'] as String?;
      final hasFix = status != null && status != 'NO_FIX';

      if (hasFix) {
        if (lastGoodFixMs != null && (ts - lastGoodFixMs) > thresholdMs) {
          return true;
        }
        if (lastGoodFixMs == null &&
            firstNoFixMs != null &&
            (ts - firstNoFixMs) > thresholdMs) {
          return true;
        }
        lastGoodFixMs = ts;
        firstNoFixMs = null;
      } else {
        firstNoFixMs ??= ts;
        final anchor = lastGoodFixMs ?? firstNoFixMs;
        if ((ts - anchor) > thresholdMs) {
          return true;
        }
      }
    }
    return false;
  }

  /// Returns detailed GPS quality & accelerometer availability breakdown for
  /// Trip Detail display and post-edit `quality_flag` re-evaluation.
  Future<TripTelemetryDetailedStats> getDetailedStats(String tripId) async {
    final db = await _dbHelper.database;
    final aggRows = await db.rawQuery(
      '''
      SELECT
        COUNT(*) AS point_count,
        SUM(CASE WHEN gps_provider_status = 'OK' THEN 1 ELSE 0 END) AS ok_count,
        SUM(CASE WHEN gps_provider_status = 'LOW_ACCURACY' THEN 1 ELSE 0 END) AS low_accuracy_count,
        SUM(CASE WHEN gps_provider_status = 'NO_FIX' THEN 1 ELSE 0 END) AS no_fix_count,
        SUM(CASE WHEN accel_mag_rms IS NOT NULL THEN 1 ELSE 0 END) AS accel_available_count
      FROM telemetry_points
      WHERE trip_id = ?;
      ''',
      [tripId],
    );

    final agg = aggRows.first;
    final hasGap = await hasGpsGapOverSeconds(tripId);

    return TripTelemetryDetailedStats(
      pointCount: (agg['point_count'] as num?)?.toInt() ?? 0,
      okCount: (agg['ok_count'] as num?)?.toInt() ?? 0,
      lowAccuracyCount: (agg['low_accuracy_count'] as num?)?.toInt() ?? 0,
      noFixCount: (agg['no_fix_count'] as num?)?.toInt() ?? 0,
      accelAvailableCount: (agg['accel_available_count'] as num?)?.toInt() ?? 0,
      hasGpsGapOver60Sec: hasGap,
    );
  }
}
