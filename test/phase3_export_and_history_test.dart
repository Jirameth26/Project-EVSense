import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/telemetry_point.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/models/vehicle.dart';
import 'package:evsense/core/database/repositories/driver_repository.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/database/repositories/vehicle_repository.dart';
import 'package:evsense/core/utils/trip_validators.dart';
import 'package:evsense/features/trip_history/application/trip_export_service.dart';
import 'package:evsense/features/trip_history/application/trip_history_notifier.dart';

class _InMemoryTripRepository extends TripRepository {
  _InMemoryTripRepository(List<Trip> initialTrips)
      : _trips = {for (final t in initialTrips) t.tripId: t},
        super(DatabaseHelper.instance);

  final Map<String, Trip> _trips;
  final Set<String> deletedTelemetryTripIds = {};

  @override
  Future<Trip?> getById(String tripId) async => _trips[tripId];

  @override
  Future<List<Trip>> getHistoryTrips({
    TripHistoryFilter filter = TripHistoryFilter.all,
  }) async {
    final list = _trips.values
        .where((t) => t.status != 'RECORDING')
        .toList()
      ..sort((a, b) => b.startTimeUtc.compareTo(a.startTimeUtc));

    return switch (filter) {
      TripHistoryFilter.all => list,
      TripHistoryFilter.unexported =>
        list.where((t) => t.status == 'COMPLETED' && !t.isExported).toList(),
      TripHistoryFilter.valid => list
          .where((t) => t.status == 'COMPLETED' && t.isValidQuality)
          .toList(),
    };
  }

  @override
  Future<void> update(Trip trip) async {
    _trips[trip.tripId] = trip;
  }

  @override
  Future<Trip> updateEditedTrip(Trip editedTrip) async {
    final existing = _trips[editedTrip.tripId];
    final wasExported = (existing?.isExported ?? false) || editedTrip.isExported;
    final normalized = wasExported
        ? editedTrip.copyWith(syncStatus: 'PENDING', exportedAtUtc: null)
        : editedTrip;
    _trips[normalized.tripId] = normalized;
    return normalized;
  }

  @override
  Future<DeletedTripPhotos> deleteTrip(String tripId) async {
    final existing = _trips.remove(tripId);
    deletedTelemetryTripIds.add(tripId);
    return DeletedTripPhotos(
      startPhotoPath: existing?.startPhotoPath,
      endPhotoPath: existing?.endPhotoPath,
    );
  }

  @override
  Future<void> markExported(
    List<String> tripIds, {
    required String exportedAtUtc,
  }) async {
    for (final id in tripIds) {
      final trip = _trips[id];
      if (trip != null) {
        _trips[id] = trip.copyWith(
          syncStatus: 'EXPORTED',
          exportedAtUtc: exportedAtUtc,
        );
      }
    }
  }
}

class _InMemoryTelemetryRepository extends TelemetryRepository {
  _InMemoryTelemetryRepository(this._pointsByTrip)
      : super(DatabaseHelper.instance);

  final Map<String, List<TelemetryPoint>> _pointsByTrip;

  @override
  Future<List<TelemetryPoint>> getByTripId(String tripId) async =>
      _pointsByTrip[tripId] ?? const [];
}

class _InMemoryDriverRepository extends DriverRepository {
  _InMemoryDriverRepository(this._drivers) : super(DatabaseHelper.instance);

  final List<Driver> _drivers;

  @override
  Future<List<Driver>> getAll() async => _drivers;
}

class _InMemoryVehicleRepository extends VehicleRepository {
  _InMemoryVehicleRepository(this._vehicles) : super(DatabaseHelper.instance);

  final List<Vehicle> _vehicles;

  @override
  Future<List<Vehicle>> getAll() async => _vehicles;
}

Trip _makeTrip({
  required String id,
  String driverId = 'D01',
  String startTimeUtc = '2026-12-21T01:30:00Z',
  double startSoc = 80.0,
  double endSoc = 70.0,
  double startOdo = 10000.0,
  double endOdo = 10035.0,
  double? calcKwh100km = 14.46,
  String? qualityFlag = 'VALID',
  String syncStatus = 'PENDING',
  String? exportedAtUtc,
  String? notes,
  String? startPhotoPath,
  String? endPhotoPath,
  String status = 'COMPLETED',
  int pointCount = 3,
}) {
  return Trip(
    tripId: id,
    appVersion: '1.0.0+1',
    deviceModel: 'realme RMX2103',
    driverId: driverId,
    vehicleId: DefaultSeedData.defaultVehicleId,
    startTimeUtc: startTimeUtc,
    endTimeUtc: '2026-12-21T02:10:00Z',
    timezoneOffsetMin: 420,
    durationSec: 2400,
    startSoc: startSoc,
    endSoc: endSoc,
    startOdoKm: startOdo,
    endOdoKm: endOdo,
    odoDistanceKm: endOdo - startOdo,
    gpsDistanceKm: 34.7,
    dashKwh100km: 14.2,
    calcKwh100km: calcKwh100km,
    driveMode: 'ECO',
    acSetting: 'NORMAL',
    passengers: 2,
    isRaining: false,
    isHeavyTraffic: true,
    isHilly: false,
    hasAuxLoad: false,
    notes: notes,
    startPhotoPath: startPhotoPath,
    endPhotoPath: endPhotoPath,
    status: status,
    qualityFlag: qualityFlag,
    pointCount: pointCount,
    syncStatus: syncStatus,
    exportedAtUtc: exportedAtUtc,
  );
}

List<TelemetryPoint> _makePoints(String tripId) => [
      TelemetryPoint(
        id: 1,
        tripId: tripId,
        timestampUtcMs: 1797816600000,
        elapsedSec: 0,
        lat: 14.0365,
        lon: 100.7289,
        speedMs: 0.0,
        bearingDeg: 0.0,
        altitudeM: 5.0,
        accuracyM: 8.2,
        userAx: 0.01,
        userAy: -0.02,
        userAz: 0.0,
        accelMagRms: 0.022,
        gpsProviderStatus: 'OK',
      ),
      TelemetryPoint(
        id: 2,
        tripId: tripId,
        timestampUtcMs: 1797816601000,
        elapsedSec: 1,
        lat: 14.0370,
        lon: 100.7295,
        speedMs: 12.5,
        bearingDeg: 45.0,
        altitudeM: 5.2,
        accuracyM: 25.0,
        userAx: null,
        userAy: null,
        userAz: null,
        accelMagRms: null,
        gpsProviderStatus: 'LOW_ACCURACY',
      ),
    ];

void main() {
  group('CsvUtils', () {
    test('escapes commas, double quotes, newlines, and nulls per RFC 4180', () {
      expect(CsvUtils.escapeField(null), '');
      expect(CsvUtils.escapeField('ธรรมดา'), 'ธรรมดา');
      expect(CsvUtils.escapeField('ฝนตก, รถติด'), '"ฝนตก, รถติด"');
      expect(CsvUtils.escapeField('ทางด่วน "โทลล์เวย์"'), '"ทางด่วน ""โทลล์เวย์"""');
      expect(CsvUtils.escapeField('บรรทัด 1\nบรรทัด 2'), '"บรรทัด 1\nบรรทัด 2"');
    });
  });

  group('TripExportService ZIP generation & sharing', () {
    late Directory tempDir;
    late File startPhoto;
    late File endPhoto;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('evsense_phase3_test_');
      startPhoto = File(p.join(tempDir.path, 'dash_start_1.jpg'))
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
      endPhoto = File(p.join(tempDir.path, 'dash_end_1.jpg'))
        ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 4, 5, 6]);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('creates ZIP WITH photos when includePhotos = true and valid UTF-8 CSVs', () async {
      final trip1 = _makeTrip(
        id: 't1',
        driverId: 'D01',
        notes: 'ทางด่วน, "ลมแรง"\nทดสอบ',
        startPhotoPath: startPhoto.path,
        endPhotoPath: endPhoto.path,
        pointCount: 2,
      );
      final trip2 = _makeTrip(
        id: 't2',
        driverId: 'D02',
        startTimeUtc: '2026-12-20T05:00:00Z',
        pointCount: 2,
      );

      final tripRepo = _InMemoryTripRepository([trip1, trip2]);
      final telemetryRepo = _InMemoryTelemetryRepository({
        't1': _makePoints('t1'),
        't2': _makePoints('t2'),
      });
      final driverRepo = _InMemoryDriverRepository(const [
        Driver(
          driverId: 'D01',
          displayName: 'พ่อ',
          createdAtUtc: '2026-12-01T00:00:00Z',
        ),
        Driver(
          driverId: 'D02',
          displayName: 'D02',
          createdAtUtc: '2026-12-01T00:00:00Z',
        ),
      ]);
      final vehicleRepo = _InMemoryVehicleRepository(
        const [DefaultSeedData.omodaC5Ev2026MaxPlus],
      );

      final service = TripExportService(
        tripRepository: tripRepo,
        telemetryRepository: telemetryRepo,
        driverRepository: driverRepo,
        vehicleRepository: vehicleRepo,
        tempDirProvider: () async => tempDir,
        nowProvider: () => DateTime(2026, 12, 21, 19, 45, 30),
      );

      final built = await service.buildZipFile(
        trips: [trip1, trip2],
        includePhotos: true,
      );

      expect(p.basename(built.file.path), 'evsense_export_20261221_194530.zip');
      expect(built.includedPhotoCount, 2);

      final archive = ZipDecoder().decodeBytes(built.file.readAsBytesSync());
      final fileNames = archive.files.map((f) => f.name).toSet();

      expect(fileNames, contains('trips_summary.csv'));
      expect(fileNames, contains('telemetry/trip_t1.csv'));
      expect(fileNames, contains('telemetry/trip_t2.csv'));
      expect(fileNames, contains('photos/trip_t1_start.jpg'));
      expect(fileNames, contains('photos/trip_t1_end.jpg'));

      final summaryRawBytes =
          archive.findFile('trips_summary.csv')!.content as List<int>;
      expect(summaryRawBytes.take(3).toList(), kUtf8BomBytes);

      final summaryCsv = utf8.decode(summaryRawBytes.sublist(3));
      expect(summaryCsv, contains('driver_id,driver_name'));
      expect(summaryCsv, contains('D01,พ่อ'));
      expect(summaryCsv, contains('D02,D02'));
      expect(summaryCsv, contains('"ทางด่วน, ""ลมแรง""\nทดสอบ"'));
      expect(summaryCsv, contains('photos/trip_t1_start.jpg'));
      expect(summaryCsv, contains('photos/trip_t1_end.jpg'));

      final telemetryRawBytes =
          archive.findFile('telemetry/trip_t1.csv')!.content as List<int>;
      expect(telemetryRawBytes.take(3).toList(), kUtf8BomBytes);

      final telemetryCsv = utf8.decode(telemetryRawBytes.sublist(3));
      final telemetryLines =
          telemetryCsv.trim().split('\n');
      expect(telemetryLines.length, 3); // 1 header + 2 points
      expect(telemetryLines.first, startsWith('id,trip_id,timestamp_utc_ms,'));
      expect(telemetryLines[1], contains('14.0365,100.7289'));
      expect(telemetryLines[2], contains('LOW_ACCURACY'));
    });

    test('defensively skips ABORTED trips in TripExportService', () async {
      final completed = _makeTrip(id: 't_ok', status: 'COMPLETED');
      final aborted = _makeTrip(id: 't_aborted', status: 'ABORTED');

      final service = TripExportService(
        tripRepository: _InMemoryTripRepository([completed, aborted]),
        telemetryRepository: _InMemoryTelemetryRepository({
          't_ok': _makePoints('t_ok'),
          't_aborted': _makePoints('t_aborted'),
        }),
        driverRepository: _InMemoryDriverRepository(const []),
        vehicleRepository: _InMemoryVehicleRepository(
          const [DefaultSeedData.omodaC5Ev2026MaxPlus],
        ),
        tempDirProvider: () async => tempDir,
      );

      final built = await service.buildZipFile(
        trips: [completed, aborted],
        includePhotos: false,
      );
      expect(built.exportedTrips.map((t) => t.tripId).toList(), ['t_ok']);

      final archive = ZipDecoder().decodeBytes(built.file.readAsBytesSync());
      final fileNames = archive.files.map((f) => f.name).toSet();
      expect(fileNames, contains('telemetry/trip_t_ok.csv'));
      expect(fileNames, isNot(contains('telemetry/trip_t_aborted.csv')));

      await expectLater(
        () => service.buildZipFile(trips: [aborted], includePhotos: false),
        throwsArgumentError,
      );
    });

    test('creates ZIP WITHOUT photos/ when includePhotos = false', () async {
      final trip1 = _makeTrip(
        id: 't1',
        startPhotoPath: startPhoto.path,
        endPhotoPath: endPhoto.path,
        pointCount: 2,
      );

      final service = TripExportService(
        tripRepository: _InMemoryTripRepository([trip1]),
        telemetryRepository: _InMemoryTelemetryRepository({
          't1': _makePoints('t1'),
        }),
        driverRepository: _InMemoryDriverRepository(const [
          Driver(
            driverId: 'D01',
            displayName: 'พ่อ',
            createdAtUtc: '2026-12-01T00:00:00Z',
          ),
        ]),
        vehicleRepository: _InMemoryVehicleRepository(
          const [DefaultSeedData.omodaC5Ev2026MaxPlus],
        ),
        tempDirProvider: () async => tempDir,
      );

      final built = await service.buildZipFile(
        trips: [trip1],
        includePhotos: false,
      );

      expect(built.includedPhotoCount, 0);

      final archive = ZipDecoder().decodeBytes(built.file.readAsBytesSync());
      final fileNames = archive.files.map((f) => f.name).toList();
      expect(fileNames, contains('trips_summary.csv'));
      expect(fileNames, contains('telemetry/trip_t1.csv'));
      expect(fileNames.any((n) => n.startsWith('photos/')), isFalse);

      final summaryCsv = utf8.decode(
        archive.findFile('trips_summary.csv')!.content as List<int>,
      );
      expect(summaryCsv, isNot(contains('photos/trip_t1_start.jpg')));
    });

    test('marks trips exported on ShareResultStatus.unavailable (Android 11 LINE) and skips on dismissed', () async {
      final trip = _makeTrip(id: 't1');
      final tripRepo = _InMemoryTripRepository([trip]);

      TripExportService buildService(ShareResultStatus status) {
        return TripExportService(
          tripRepository: tripRepo,
          telemetryRepository: _InMemoryTelemetryRepository({'t1': _makePoints('t1')}),
          driverRepository: _InMemoryDriverRepository(const []),
          vehicleRepository: _InMemoryVehicleRepository(
            const [DefaultSeedData.omodaC5Ev2026MaxPlus],
          ),
          tempDirProvider: () async => tempDir,
          nowProvider: () => DateTime.utc(2026, 12, 21, 12, 0, 0),
          shareXFiles: (files, {subject, text}) async =>
              ShareResult('line', status),
        );
      }

      // 1. Dismissed -> remains PENDING
      final dismissed = await buildService(ShareResultStatus.dismissed)
          .exportAndShare(trips: [trip], includePhotos: false);
      expect(dismissed.wasMarkedExported, isFalse);
      expect((await tripRepo.getById('t1'))!.isExported, isFalse);

      // 2. Unavailable (Android 11) -> marks EXPORTED and sets exportedAtUtc
      final unavailable = await buildService(ShareResultStatus.unavailable)
          .exportAndShare(trips: [trip], includePhotos: false);
      expect(unavailable.wasMarkedExported, isTrue);
      final updated = (await tripRepo.getById('t1'))!;
      expect(updated.syncStatus, 'EXPORTED');
      expect(updated.exportedAtUtc, '2026-12-21T12:00:00.000Z');
    });
  });

  group('History filtering, editing recalculation & deletion cleanup', () {
    test('editing an exported trip recalculates metrics, handles CHARGED_MID_TRIP, and resets sync_status', () async {
      final exportedTrip = _makeTrip(
        id: 't_edit',
        startSoc: 80.0,
        endSoc: 76.0,
        startOdo: 10000.0,
        endOdo: 10010.0, // 10 km -> SHORT_TRIP
        qualityFlag: 'SHORT_TRIP',
        syncStatus: 'EXPORTED',
        exportedAtUtc: '2026-12-21T03:00:00Z',
      );
      final tripRepo = _InMemoryTripRepository([exportedTrip]);

      // Edit to 25 km (VALID)
      final evalValid = TripValidators.evaluateEndTrip(
        startSoc: 80.0,
        endSoc: 72.0,
        startOdoKm: 10000.0,
        endOdoKm: 10025.0,
        batteryKwh: DefaultSeedData.omodaC5Ev2026MaxPlus.batteryKwh,
        pointCount: 1500,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
      );
      final savedValid = await tripRepo.updateEditedTrip(
        exportedTrip.copyWith(
          endSoc: 72.0,
          endOdoKm: 10025.0,
          odoDistanceKm: evalValid.odoDistanceKm,
          calcKwh100km: evalValid.calcKwh100km,
          qualityFlag: evalValid.qualityFlag,
        ),
      );
      expect(savedValid.odoDistanceKm, closeTo(25.0, 1e-6));
      expect(savedValid.calcKwh100km, closeTo((8.0 * 50.6) / 25.0, 1e-6));
      expect(savedValid.qualityFlag, 'VALID');
      expect(savedValid.syncStatus, 'PENDING');
      expect(savedValid.exportedAtUtc, isNull);

      // Edit to CHARGED_MID_TRIP -> calc_kwh_100km MUST be null
      final evalCharged = TripValidators.evaluateEndTrip(
        startSoc: 50.0,
        endSoc: 85.0,
        startOdoKm: 10000.0,
        endOdoKm: 10040.0,
        batteryKwh: DefaultSeedData.omodaC5Ev2026MaxPlus.batteryKwh,
        pointCount: 1500,
        noFixCount: 0,
        hasGpsGapOver60Sec: false,
      );
      expect(evalCharged.calcKwh100km, isNull);
      expect(evalCharged.qualityFlag, 'CHARGED_MID_TRIP');
    });

    test('deleteTripWithPhotos deletes DB record, telemetry, and physical photo files', () async {
      final tempDir = await Directory.systemTemp.createTemp('evsense_del_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final startFile = File(p.join(tempDir.path, 'start.jpg'))
        ..writeAsBytesSync([1, 2, 3]);
      final endFile = File(p.join(tempDir.path, 'end.jpg'))
        ..writeAsBytesSync([4, 5, 6]);

      final trip1 = _makeTrip(
        id: 't_del',
        startPhotoPath: startFile.path,
        endPhotoPath: endFile.path,
      );
      final trip2 = _makeTrip(
        id: 't_keep',
        syncStatus: 'EXPORTED',
        exportedAtUtc: '2026-12-21T04:00:00Z',
      );
      final tripRepo = _InMemoryTripRepository([trip1, trip2]);

      final container = ProviderContainer(
        overrides: [
          tripRepositoryProvider.overrideWithValue(tripRepo),
          driverRepositoryProvider.overrideWithValue(
            _InMemoryDriverRepository(const []),
          ),
          vehicleRepositoryProvider.overrideWithValue(
            _InMemoryVehicleRepository(
              const [DefaultSeedData.omodaC5Ev2026MaxPlus],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(tripHistoryProvider.notifier).load();
      expect(container.read(tripHistoryProvider).allTrips.length, 2);
      expect(container.read(tripHistoryProvider).unexportedTrips.length, 1);

      await container
          .read(tripHistoryProvider.notifier)
          .deleteTripWithPhotos(trip1);

      expect(await tripRepo.getById('t_del'), isNull);
      expect(tripRepo.deletedTelemetryTripIds, contains('t_del'));
      expect(startFile.existsSync(), isFalse);
      expect(endFile.existsSync(), isFalse);
      expect(container.read(tripHistoryProvider).allTrips.length, 1);
      expect(container.read(tripHistoryProvider).unexportedTrips, isEmpty);
    });

    test('filters history trips accurately by all, unexported, and valid', () async {
      final tValidPending = _makeTrip(id: 't1', qualityFlag: 'VALID');
      final tShortExported = _makeTrip(
        id: 't2',
        qualityFlag: 'SHORT_TRIP',
        syncStatus: 'EXPORTED',
        exportedAtUtc: '2026-12-21T04:00:00Z',
      );
      final tValidExported = _makeTrip(
        id: 't3',
        qualityFlag: 'VALID',
        syncStatus: 'EXPORTED',
        exportedAtUtc: '2026-12-21T05:00:00Z',
      );

      final tripRepo = _InMemoryTripRepository([
        tValidPending,
        tShortExported,
        tValidExported,
      ]);

      expect((await tripRepo.getHistoryTrips(filter: TripHistoryFilter.all)).length, 3);
      expect(
        (await tripRepo.getHistoryTrips(filter: TripHistoryFilter.unexported))
            .map((t) => t.tripId)
            .toList(),
        ['t1'],
      );
      expect(
        (await tripRepo.getHistoryTrips(filter: TripHistoryFilter.valid))
            .map((t) => t.tripId)
            .toSet(),
        {'t1', 't3'},
      );
    });

    test('TripHistoryNotifier selectAllVisible and toggleSelect always skip ABORTED trips', () async {
      final completed = _makeTrip(id: 't_done', status: 'COMPLETED');
      final aborted = _makeTrip(id: 't_abort', status: 'ABORTED');

      final container = ProviderContainer(
        overrides: [
          tripRepositoryProvider.overrideWithValue(
            _InMemoryTripRepository([completed, aborted]),
          ),
          driverRepositoryProvider.overrideWithValue(
            _InMemoryDriverRepository(const []),
          ),
          vehicleRepositoryProvider.overrideWithValue(
            _InMemoryVehicleRepository(
              const [DefaultSeedData.omodaC5Ev2026MaxPlus],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(tripHistoryProvider.notifier);
      await notifier.load();

      notifier.toggleSelect('t_abort');
      expect(container.read(tripHistoryProvider).selectedTripIds, isEmpty);

      notifier.selectAllVisible();
      expect(
        container.read(tripHistoryProvider).selectedTripIds,
        {'t_done'},
      );
      expect(
        container.read(tripHistoryProvider).selectedTrips.map((t) => t.tripId).toList(),
        ['t_done'],
      );
    });
  });
}
