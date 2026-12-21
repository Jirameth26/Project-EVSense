import 'package:sqflite/sqflite.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/models/trip.dart';

enum TripHistoryFilter {
  all,
  unexported,
  valid,
}

class DeletedTripPhotos {
  const DeletedTripPhotos({
    this.startPhotoPath,
    this.endPhotoPath,
  });

  final String? startPhotoPath;
  final String? endPhotoPath;
}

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

  /// Returns non-recording trips ordered newest-first, supporting filtering by
  /// [TripHistoryFilter].
  Future<List<Trip>> getHistoryTrips({
    TripHistoryFilter filter = TripHistoryFilter.all,
  }) async {
    final db = await _dbHelper.database;
    final (String where, List<Object?> whereArgs) = switch (filter) {
      TripHistoryFilter.all => ('status != ?', <Object?>['RECORDING']),
      TripHistoryFilter.unexported => (
          "status = ? AND (sync_status != 'EXPORTED' OR exported_at_utc IS NULL)",
          <Object?>['COMPLETED'],
        ),
      TripHistoryFilter.valid => (
          'status = ? AND quality_flag = ?',
          <Object?>['COMPLETED', 'VALID'],
        ),
    };

    final rows = await db.query(
      'trips',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'start_time_utc DESC',
    );
    return rows.map(Trip.fromMap).toList();
  }

  /// Fetches multiple trips by their [tripIds], ordered newest-first.
  Future<List<Trip>> getByIds(List<String> tripIds) async {
    if (tripIds.isEmpty) return const [];
    final db = await _dbHelper.database;
    final placeholders = List.filled(tripIds.length, '?').join(', ');
    final rows = await db.query(
      'trips',
      where: 'trip_id IN ($placeholders)',
      whereArgs: tripIds,
      orderBy: 'start_time_utc DESC',
    );
    return rows.map(Trip.fromMap).toList();
  }

  /// Updates an edited trip from History/Detail.
  ///
  /// Per Hard Rule 9: if the trip was previously `'EXPORTED'`, resets
  /// `sync_status = 'PENDING'` and clears `exported_at_utc = null` so the
  /// updated ground truth is flagged for re-export.
  Future<Trip> updateEditedTrip(Trip editedTrip) async {
    final normalized = editedTrip.isExported
        ? editedTrip.copyWith(
            syncStatus: 'PENDING',
            exportedAtUtc: null,
          )
        : editedTrip;
    await update(normalized);
    return normalized;
  }

  /// Deletes a trip row and its telemetry points inside a transaction,
  /// returning the local photo paths so the caller can clean up files on disk.
  Future<DeletedTripPhotos> deleteTrip(String tripId) async {
    final db = await _dbHelper.database;
    final existing = await getById(tripId);
    final photos = DeletedTripPhotos(
      startPhotoPath: existing?.startPhotoPath,
      endPhotoPath: existing?.endPhotoPath,
    );

    await db.transaction((txn) async {
      await txn.delete(
        'telemetry_points',
        where: 'trip_id = ?',
        whereArgs: [tripId],
      );
      await txn.delete(
        'trips',
        where: 'trip_id = ?',
        whereArgs: [tripId],
      );
    });

    return photos;
  }

  /// Marks the given [tripIds] as exported at [exportedAtUtc] (ISO-8601 UTC).
  /// Non-destructive: never deletes trips from SQLite (Hard Rule 9).
  Future<void> markExported(
    List<String> tripIds, {
    required String exportedAtUtc,
  }) async {
    if (tripIds.isEmpty) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final id in tripIds) {
        batch.update(
          'trips',
          {
            'sync_status': 'EXPORTED',
            'exported_at_utc': exportedAtUtc,
          },
          where: 'trip_id = ?',
          whereArgs: [id],
        );
      }
      await batch.commit(noResult: true);
    });
  }
}
