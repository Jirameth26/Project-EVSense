import 'package:sqflite/sqflite.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/models/trip.dart';

class TripRepository {
  TripRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<void> insert(Trip trip) async {
    final db = await _dbHelper.database;
    await db.insert(
      'trips',
      trip.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Trip?> getById(String tripId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'trips',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Trip.fromMap(rows.first);
  }

  /// Returns the most recent trip with `status = 'RECORDING'`, if any.
  /// Used on app startup for Crash Recovery and service re-attachment.
  Future<Trip?> getActiveRecordingTrip() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'trips',
      where: 'status = ?',
      whereArgs: ['RECORDING'],
      orderBy: 'start_time_utc DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Trip.fromMap(rows.first);
  }

  Future<List<Trip>> getAll() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'trips',
      orderBy: 'start_time_utc DESC',
    );
    return rows.map(Trip.fromMap).toList();
  }

  /// Lightweight progress update called alongside 5-second telemetry batch flushes.
  Future<void> updateRecordingProgress({
    required String tripId,
    required int pointCount,
    required double gpsDistanceKm,
    required int durationSec,
  }) async {
    final db = await _dbHelper.database;
    await db.update(
      'trips',
      {
        'point_count': pointCount,
        'gps_distance_km': gpsDistanceKm,
        'duration_sec': durationSec,
      },
      where: 'trip_id = ?',
      whereArgs: [tripId],
    );
  }

  Future<void> markAborted({
    required String tripId,
    required String endTimeUtc,
    required int durationSec,
    required double gpsDistanceKm,
    required int pointCount,
  }) async {
    final db = await _dbHelper.database;
    await db.update(
      'trips',
      {
        'status': 'ABORTED',
        'end_time_utc': endTimeUtc,
        'duration_sec': durationSec,
        'gps_distance_km': gpsDistanceKm,
        'point_count': pointCount,
      },
      where: 'trip_id = ?',
      whereArgs: [tripId],
    );
  }

  Future<void> update(Trip trip) async {
    final db = await _dbHelper.database;
    await db.update(
      'trips',
      trip.toMap(),
      where: 'trip_id = ?',
      whereArgs: [trip.tripId],
    );
  }

  /// Returns `end_odo_km` from the most recently completed trip (optionally
  /// filtered by [vehicleId]) to help drivers verify their starting odometer.
  Future<double?> getLatestCompletedOdometerKm({String? vehicleId}) async {
    final db = await _dbHelper.database;
    final where = vehicleId != null
        ? 'status = ? AND end_odo_km IS NOT NULL AND vehicle_id = ?'
        : 'status = ? AND end_odo_km IS NOT NULL';
    final whereArgs = vehicleId != null
        ? <Object?>['COMPLETED', vehicleId]
        : <Object?>['COMPLETED'];

    final rows = await db.query(
      'trips',
      columns: ['end_odo_km'],
      where: where,
      whereArgs: whereArgs,
      orderBy: 'COALESCE(end_time_utc, start_time_utc) DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (rows.first['end_odo_km'] as num?)?.toDouble();
  }
}
