import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/telemetry_point.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/repositories/driver_repository.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/database/repositories/vehicle_repository.dart';

typedef ShareXFilesCallback = Future<ShareResult> Function(
  List<XFile> files, {
  String? subject,
  String? text,
});

typedef TempDirProvider = Future<Directory> Function();

final tripExportServiceProvider = Provider<TripExportService>(
  (ref) => TripExportService(
    tripRepository: ref.watch(tripRepositoryProvider),
    telemetryRepository: ref.watch(telemetryRepositoryProvider),
    driverRepository: ref.watch(driverRepositoryProvider),
    vehicleRepository: ref.watch(vehicleRepositoryProvider),
  ),
);

/// RFC 4180-compliant UTF-8 CSV helpers for Python/Pandas ingestion.
abstract final class CsvUtils {
  static String escapeField(Object? value) {
    if (value == null) return '';
    final str = value.toString();
    final needsQuotes = str.contains(',') ||
        str.contains('"') ||
        str.contains('\n') ||
        str.contains('\r');
    if (!needsQuotes) return str;
    return '"${str.replaceAll('"', '""')}"';
  }

  static String formatRow(List<Object?> fields) =>
      fields.map(escapeField).join(',');

  static String buildCsv({
    required List<String> headers,
    required List<List<Object?>> rows,
  }) {
    final buffer = StringBuffer()..writeln(formatRow(headers));
    for (final row in rows) {
      buffer.writeln(formatRow(row));
    }
    return buffer.toString();
  }
}

/// Pure, isolate-safe payload for encoding a single trip into the export ZIP.
class ExportTripPayload {
  const ExportTripPayload({
    required this.trip,
    required this.driverName,
    required this.vehicleLabel,
    required this.batteryKwh,
    required this.telemetryPoints,
  });

  final Trip trip;
  final String driverName;
  final String vehicleLabel;
  final double batteryKwh;
  final List<TelemetryPoint> telemetryPoints;
}

class EncodedExportZip {
  const EncodedExportZip({
    required this.bytes,
    required this.includedPhotoCount,
  });

  final Uint8List bytes;
  final int includedPhotoCount;
}

class TripExportResult {
  const TripExportResult({
    required this.zipFilePath,
    required this.tripIds,
    required this.includedPhotoCount,
    required this.wasMarkedExported,
    required this.shareStatus,
    this.exportedAtUtc,
  });

  final String zipFilePath;
  final List<String> tripIds;
  final int includedPhotoCount;
  final bool wasMarkedExported;
  final ShareResultStatus shareStatus;
  final String? exportedAtUtc;
}

/// UTF-8 Byte Order Mark (`0xEF, 0xBB, 0xBF`) prepended to CSV files so
/// Microsoft Excel on macOS/Windows renders Thai text without mojibake.
const List<int> kUtf8BomBytes = <int>[0xEF, 0xBB, 0xBF];

/// Top-level isolate entry point that encodes CSVs and optional dashboard
/// photos into a `.zip` archive without blocking the Flutter UI thread.
EncodedExportZip encodeExportZipBytes({
  required List<ExportTripPayload> payloads,
  required bool includePhotos,
}) {
  final archive = Archive();
  var includedPhotoCount = 0;

  const summaryHeaders = <String>[
    'trip_id',
    'schema_version',
    'app_version',
    'device_model',
    'driver_id',
    'driver_name',
    'vehicle_id',
    'vehicle_label',
    'battery_kwh',
    'start_time_utc',
    'end_time_utc',
    'timezone_offset_min',
    'duration_sec',
    'start_soc',
    'end_soc',
    'start_odo_km',
    'end_odo_km',
    'odo_distance_km',
    'gps_distance_km',
    'dash_kwh_100km',
    'calc_kwh_100km',
    'drive_mode',
    'ac_setting',
    'passengers',
    'is_raining',
    'is_heavy_traffic',
    'is_hilly',
    'has_aux_load',
    'notes',
    'start_photo_file',
    'end_photo_file',
    'status',
    'quality_flag',
    'point_count',
    'sync_status',
    'exported_at_utc',
  ];

  const telemetryHeaders = <String>[
    'id',
    'trip_id',
    'timestamp_utc_ms',
    'elapsed_sec',
    'lat',
    'lon',
    'speed_ms',
    'bearing_deg',
    'altitude_m',
    'accuracy_m',
    'speed_accuracy_ms',
    'user_ax',
    'user_ay',
    'user_az',
    'accel_mag_rms',
    'gps_provider_status',
  ];

  final summaryRows = <List<Object?>>[];

  for (final payload in payloads) {
    final trip = payload.trip;
    String startPhotoArchivePath = '';
    String endPhotoArchivePath = '';

    if (includePhotos) {
      final startPath = trip.startPhotoPath;
      if (startPath != null && startPath.isNotEmpty) {
        final file = File(startPath);
        if (file.existsSync()) {
          final bytes = file.readAsBytesSync();
          startPhotoArchivePath = 'photos/trip_${trip.tripId}_start.jpg';
          archive.addFile(
            ArchiveFile(startPhotoArchivePath, bytes.length, bytes),
          );
          includedPhotoCount++;
        }
      }

      final endPath = trip.endPhotoPath;
      if (endPath != null && endPath.isNotEmpty) {
        final file = File(endPath);
        if (file.existsSync()) {
          final bytes = file.readAsBytesSync();
          endPhotoArchivePath = 'photos/trip_${trip.tripId}_end.jpg';
          archive.addFile(
            ArchiveFile(endPhotoArchivePath, bytes.length, bytes),
          );
          includedPhotoCount++;
        }
      }
    }

    summaryRows.add([
      trip.tripId,
      trip.schemaVersion,
      trip.appVersion,
      trip.deviceModel,
      trip.driverId,
      payload.driverName,
      trip.vehicleId,
      payload.vehicleLabel,
      payload.batteryKwh,
      trip.startTimeUtc,
      trip.endTimeUtc,
      trip.timezoneOffsetMin,
      trip.durationSec,
      trip.startSoc,
      trip.endSoc,
      trip.startOdoKm,
      trip.endOdoKm,
      trip.odoDistanceKm,
      trip.gpsDistanceKm,
      trip.dashKwh100km,
      trip.calcKwh100km,
      trip.driveMode,
      trip.acSetting,
      trip.passengers,
      trip.isRaining ? 1 : 0,
      trip.isHeavyTraffic ? 1 : 0,
      trip.isHilly ? 1 : 0,
      trip.hasAuxLoad ? 1 : 0,
      trip.notes,
      startPhotoArchivePath.isEmpty ? null : startPhotoArchivePath,
      endPhotoArchivePath.isEmpty ? null : endPhotoArchivePath,
      trip.status,
      trip.qualityFlag,
      trip.pointCount,
      trip.syncStatus,
      trip.exportedAtUtc,
    ]);

    final telemetryRows = <List<Object?>>[
      for (final pt in payload.telemetryPoints)
        [
          pt.id,
          pt.tripId,
          pt.timestampUtcMs,
          pt.elapsedSec,
          pt.lat,
          pt.lon,
          pt.speedMs,
          pt.bearingDeg,
          pt.altitudeM,
          pt.accuracyM,
          pt.speedAccuracyMs,
          pt.userAx,
          pt.userAy,
          pt.userAz,
          pt.accelMagRms,
          pt.gpsProviderStatus,
        ],
    ];

    final telemetryCsv = CsvUtils.buildCsv(
      headers: telemetryHeaders,
      rows: telemetryRows,
    );
    final telemetryBytes = Uint8List.fromList([
      ...kUtf8BomBytes,
      ...utf8.encode(telemetryCsv),
    ]);
    archive.addFile(
      ArchiveFile(
        'telemetry/trip_${trip.tripId}.csv',
        telemetryBytes.length,
        telemetryBytes,
      ),
    );
  }

  final summaryCsv = CsvUtils.buildCsv(
    headers: summaryHeaders,
    rows: summaryRows,
  );
  final summaryBytes = Uint8List.fromList([
    ...kUtf8BomBytes,
    ...utf8.encode(summaryCsv),
  ]);
  archive.addFile(
    ArchiveFile('trips_summary.csv', summaryBytes.length, summaryBytes),
  );

  final encoded = ZipEncoder().encode(archive);
  return EncodedExportZip(
    bytes: Uint8List.fromList(encoded),
    includedPhotoCount: includedPhotoCount,
  );
}

class TripExportService {
  TripExportService({
    required this.tripRepository,
    required this.telemetryRepository,
    required this.driverRepository,
    required this.vehicleRepository,
    ShareXFilesCallback? shareXFiles,
    TempDirProvider? tempDirProvider,
    DateTime Function()? nowProvider,
  })  : _shareXFiles = shareXFiles ?? _defaultShareXFiles,
        _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
        _nowProvider = nowProvider ?? DateTime.now;

  final TripRepository tripRepository;
  final TelemetryRepository telemetryRepository;
  final DriverRepository driverRepository;
  final VehicleRepository vehicleRepository;
  final ShareXFilesCallback _shareXFiles;
  final TempDirProvider _tempDirProvider;
  final DateTime Function() _nowProvider;

  static Future<ShareResult> _defaultShareXFiles(
    List<XFile> files, {
    String? subject,
    String? text,
  }) {
    return Share.shareXFiles(files, subject: subject, text: text);
  }

  /// Counts how many dashboard photo files attached to [trips] actually exist
  /// on disk.
  static int countExistingPhotos(List<Trip> trips) {
    var count = 0;
    for (final trip in trips) {
      if (_fileExists(trip.startPhotoPath)) count++;
      if (_fileExists(trip.endPhotoPath)) count++;
    }
    return count;
  }

  static bool _fileExists(String? path) {
    if (path == null || path.isEmpty) return false;
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Builds `evsense_export_YYYYMMDD_HHmmss.zip` in local time inside the app's
  /// temporary directory using a background isolate.
  ///
  /// Defensively filters out non-completed (e.g. `ABORTED`) trips so cancelled
  /// trips are never packaged into an export archive.
  Future<({File file, int includedPhotoCount, List<Trip> exportedTrips})>
      buildZipFile({
    required List<Trip> trips,
    required bool includePhotos,
  }) async {
    final completedTrips =
        trips.where((t) => t.status == 'COMPLETED').toList();
    if (completedTrips.isEmpty) {
      throw ArgumentError('Select at least 1 completed trip to export');
    }

    final drivers = await driverRepository.getAll();
    final vehicles = await vehicleRepository.getAll();
    final driversById = {for (final d in drivers) d.driverId: d};
    final vehiclesById = {for (final v in vehicles) v.vehicleId: v};

    final payloads = <ExportTripPayload>[];
    for (final trip in completedTrips) {
      final points = await telemetryRepository.getByTripId(trip.tripId);
      final driver = driversById[trip.driverId];
      final vehicle = vehiclesById[trip.vehicleId] ??
          DefaultSeedData.omodaC5Ev2026MaxPlus;
      payloads.add(
        ExportTripPayload(
          trip: trip,
          driverName: driver?.uiLabel ?? trip.driverId,
          vehicleLabel: vehicle.displayLabel,
          batteryKwh: vehicle.batteryKwh,
          telemetryPoints: points,
        ),
      );
    }

    final encoded = await Isolate.run(
      () => encodeExportZipBytes(
        payloads: payloads,
        includePhotos: includePhotos,
      ),
    );

    final tempDir = await _tempDirProvider();
    await _cleanupOldExportZips(tempDir);
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(_nowProvider());
    final fileName = 'evsense_export_$stamp.zip';
    final zipFile = File(p.join(tempDir.path, fileName));
    await zipFile.writeAsBytes(encoded.bytes, flush: true);

    return (
      file: zipFile,
      includedPhotoCount: encoded.includedPhotoCount,
      exportedTrips: completedTrips,
    );
  }

  /// Best-effort cleanup of older temporary `evsense_export_*.zip` archives so
  /// repeated exports do not accumulate indefinitely in the cache directory.
  Future<void> _cleanupOldExportZips(Directory tempDir) async {
    try {
      await for (final entity in tempDir.list()) {
        if (entity is File) {
          final name = p.basename(entity.path);
          if (name.startsWith('evsense_export_') && name.endsWith('.zip')) {
            await entity.delete();
          }
        }
      }
    } catch (_) {
      // Best-effort cleanup only; never block export.
    }
  }

  /// Creates the export `.zip`, opens the Android Share Sheet, and marks the
  /// trips as exported in SQLite unless the user explicitly dismissed the sheet.
  ///
  /// On Android 11 (e.g. RMX2103), `share_plus` frequently returns
  /// [ShareResultStatus.unavailable] when sharing to apps such as LINE, so both
  /// `success` and `unavailable` are treated as completed shares.
  Future<TripExportResult> exportAndShare({
    required List<Trip> trips,
    required bool includePhotos,
  }) async {
    final built = await buildZipFile(
      trips: trips,
      includePhotos: includePhotos,
    );

    final exportedTrips = built.exportedTrips;
    final tripCount = exportedTrips.length;
    final shareResult = await _shareXFiles(
      [XFile(built.file.path, mimeType: 'application/zip')],
      subject: 'EVSense Logger Export ($tripCount trips)',
      text: includePhotos && built.includedPhotoCount > 0
          ? 'EVSense export: $tripCount trips (CSV + ${built.includedPhotoCount} photos)'
          : 'EVSense export: $tripCount trips (CSV only)',
    );

    final tripIds = exportedTrips.map((t) => t.tripId).toList();
    final shouldMarkExported =
        shareResult.status != ShareResultStatus.dismissed;
    String? exportedAtUtc;

    if (shouldMarkExported) {
      exportedAtUtc = _nowProvider().toUtc().toIso8601String();
      await tripRepository.markExported(
        tripIds,
        exportedAtUtc: exportedAtUtc,
      );
    }

    return TripExportResult(
      zipFilePath: built.file.path,
      tripIds: tripIds,
      includedPhotoCount: built.includedPhotoCount,
      wasMarkedExported: shouldMarkExported,
      shareStatus: shareResult.status,
      exportedAtUtc: exportedAtUtc,
    );
  }
}
