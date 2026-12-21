import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_theme.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/features/trip_history/application/trip_history_notifier.dart';
import 'package:evsense/features/trip_history/presentation/export_options_sheet.dart';
import 'package:evsense/features/trip_history/presentation/history_screen.dart';
import 'package:evsense/features/trip_history/presentation/trip_detail_screen.dart';
import 'package:evsense/features/trip_logger/presentation/end_trip_screen.dart';

class _FakeTripHistoryNotifier extends TripHistoryNotifier {
  _FakeTripHistoryNotifier(this._initial);

  final TripHistoryState _initial;
  final List<String> deletedIds = [];

  @override
  TripHistoryState build() => _initial;

  @override
  Future<void> load() async {}

  @override
  Future<void> deleteTripWithPhotos(Trip trip) async {
    deletedIds.add(trip.tripId);
    state = state.copyWith(
      allTrips: state.allTrips.where((t) => t.tripId != trip.tripId).toList(),
    );
  }
}

class _FakeTripRepositoryForEdit extends TripRepository {
  _FakeTripRepositoryForEdit() : super(DatabaseHelper.instance);

  Trip? lastEditedTrip;

  @override
  Future<Trip> updateEditedTrip(Trip editedTrip) async {
    final normalized = editedTrip.isExported
        ? editedTrip.copyWith(syncStatus: 'PENDING', exportedAtUtc: null)
        : editedTrip;
    lastEditedTrip = normalized;
    return normalized;
  }
}

Trip _sampleCompletedTrip({
  required String id,
  String driverId = 'D01',
  double startSoc = 80.0,
  double endSoc = 70.0,
  double startOdo = 10000.0,
  double endOdo = 10030.0,
  double? calcKwh100km = 16.87,
  String qualityFlag = 'VALID',
  String status = 'COMPLETED',
  String syncStatus = 'PENDING',
  String? exportedAtUtc,
  String? startPhotoPath,
  String? endPhotoPath,
  double gpsDistanceKm = 29.8,
  int pointCount = 2100,
}) {
  return Trip(
    tripId: id,
    appVersion: '1.0.0+1',
    deviceModel: 'realme RMX2103',
    driverId: driverId,
    vehicleId: DefaultSeedData.defaultVehicleId,
    startTimeUtc: '2026-12-21T01:30:00Z',
    endTimeUtc: '2026-12-21T02:05:00Z',
    timezoneOffsetMin: 420,
    durationSec: 2100,
    startSoc: startSoc,
    endSoc: endSoc,
    startOdoKm: startOdo,
    endOdoKm: endOdo,
    odoDistanceKm: endOdo - startOdo,
    gpsDistanceKm: gpsDistanceKm,
    dashKwh100km: 15.5,
    calcKwh100km: calcKwh100km,
    driveMode: 'ECO',
    acSetting: 'NORMAL',
    passengers: 2,
    isRaining: true,
    isHeavyTraffic: false,
    isHilly: false,
    hasAuxLoad: false,
    notes: 'ทดสอบเส้นทาง',
    startPhotoPath: startPhotoPath,
    endPhotoPath: endPhotoPath,
    status: status,
    qualityFlag: qualityFlag,
    pointCount: pointCount,
    syncStatus: syncStatus,
    exportedAtUtc: exportedAtUtc,
  );
}

Widget _wrap({
  required Widget child,
  List<Override> overrides = const [],
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.light,
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: inner!,
      ),
      home: child,
    ),
  );
}

void main() {
  group('HistoryScreen widget tests (360dp RMX2103)', () {
    testWidgets('renders filters, quick export 1A, multi-select, and delete dialog without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final trips = [
        _sampleCompletedTrip(id: 't1', driverId: 'D01', qualityFlag: 'VALID'),
        _sampleCompletedTrip(
          id: 't2',
          driverId: 'D02',
          startOdo: 10030,
          endOdo: 10040,
          qualityFlag: 'ODO_GPS_MISMATCH',
          syncStatus: 'EXPORTED',
          exportedAtUtc: '2026-12-21T03:00:00Z',
        ),
        _sampleCompletedTrip(
          id: 't_abort',
          driverId: 'D01',
          status: 'ABORTED',
          qualityFlag: '',
        ),
      ];

      final fakeNotifier = _FakeTripHistoryNotifier(
        TripHistoryState(
          allTrips: trips,
          driversById: const {
            'D01': Driver(
              driverId: 'D01',
              displayName: 'พ่อ',
              createdAtUtc: '2026-12-01T00:00:00Z',
            ),
          },
          isLoading: false,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          child: const HistoryScreen(),
          textScale: 1.2,
          overrides: [
            tripHistoryProvider.overrideWith(() => fakeNotifier),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Target 100 VALID trips (only t1 is VALID; t2 is ODO_GPS_MISMATCH; t_abort is ABORTED)
      expect(find.text('เก็บแล้ว 1 / 100 ทริป (VALID)'), findsOneWidget);

      // Quick export 1A button shows 1 unexported completed trip
      expect(find.byKey(const ValueKey('quick_export_unexported_button')), findsOneWidget);
      expect(find.text('ส่งออกทริปที่ยังไม่เคยส่ง (1 ทริป)'), findsOneWidget);

      // Driver nickname vs fallback ID & anomaly badge
      expect(find.text('พ่อ'), findsAtLeastNWidgets(1));
      expect(find.text('D02'), findsOneWidget);
      expect(find.text('ODO_GPS_MISMATCH'), findsOneWidget);
      expect(find.text('ส่งออกแล้ว'), findsOneWidget);

      // Filter by VALID
      await tester.tap(find.byKey(const ValueKey('filter_chip_valid')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip_card_t1')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip_card_t2')), findsNothing);
      expect(find.byKey(const ValueKey('trip_card_t_abort')), findsNothing);

      // Filter back to all
      await tester.tap(find.byKey(const ValueKey('filter_chip_all')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip_card_t2')), findsOneWidget);

      // Enter Multi-select mode & select all: ABORTED has no checkbox and is NOT selected
      await tester.tap(find.byKey(const ValueKey('enter_selection_mode_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip_checkbox_t1')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip_checkbox_t_abort')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('select_all_visible_button')));
      await tester.pumpAndSettle();
      expect(find.text('เลือกแล้ว 2 ทริป'), findsOneWidget);
      expect(find.text('ส่งออกที่เลือก (2 ทริป)'), findsOneWidget);

      // Exit selection mode
      await tester.tap(find.byKey(const ValueKey('exit_selection_mode_button')));
      await tester.pumpAndSettle();

      // Delete confirmation dialog
      await tester.tap(find.byKey(const ValueKey('delete_trip_t1')));
      await tester.pumpAndSettle();
      expect(find.text('ยืนยันการลบทริปถาวร'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm_delete_trip_button')));
      await tester.pumpAndSettle();

      expect(fakeNotifier.deletedIds, ['t1']);
      expect(find.byKey(const ValueKey('trip_card_t1')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows friendly Empty State when no trips exist', (tester) async {
      final fakeNotifier = _FakeTripHistoryNotifier(
        const TripHistoryState(allTrips: [], isLoading: false),
      );

      await tester.pumpWidget(
        _wrap(
          child: const HistoryScreen(),
          overrides: [
            tripHistoryProvider.overrideWith(() => fakeNotifier),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ยังไม่มีประวัติทริป'), findsOneWidget);
      expect(find.byKey(const ValueKey('quick_export_unexported_button')), findsNothing);
    });
  });

  group('TripDetailScreen & Edit Mode widget tests', () {
    testWidgets('displays trip details, opens photo viewer, and edits trip with recalculation',
        (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final trip = _sampleCompletedTrip(
        id: 't_detail',
        startPhotoPath: '/tmp/nonexistent_start.jpg',
        syncStatus: 'EXPORTED',
        exportedAtUtc: '2026-12-21T03:00:00Z',
      );
      final fakeTripRepo = _FakeTripRepositoryForEdit();
      final fakeHistoryNotifier = _FakeTripHistoryNotifier(
        TripHistoryState(allTrips: [trip], isLoading: false),
      );

      final detailContext = TripDetailContext(
        trip: trip,
        vehicle: DefaultSeedData.omodaC5Ev2026MaxPlus,
        driverLabel: 'พ่อ',
        stats: const TripTelemetryDetailedStats(
          pointCount: 2100,
          okCount: 2050,
          lowAccuracyCount: 48,
          noFixCount: 2,
          accelAvailableCount: 2100,
          hasGpsGapOver60Sec: false,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          child: const TripDetailScreen(tripId: 't_detail'),
          overrides: [
            tripDetailContextProvider('t_detail')
                .overrideWith((ref) async => detailContext),
            tripRepositoryProvider.overrideWithValue(fakeTripRepo),
            tripHistoryProvider.overrideWith(() => fakeHistoryNotifier),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('รายละเอียดทริป'), findsOneWidget);
      expect(find.text('30 กม.'), findsOneWidget);
      expect(find.textContaining('พ่อ (D01)'), findsOneWidget);

      // Tap photo tile to open InteractiveViewer dialog
      await tester.ensureVisible(
        find.byKey(const ValueKey('detail_start_photo_tile')),
      );
      await tester.tap(find.byKey(const ValueKey('detail_start_photo_tile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('photo_viewer_close_button')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('photo_viewer_close_button')));
      await tester.pumpAndSettle();

      // Enter Edit Mode
      await tester.tap(find.byKey(const ValueKey('detail_edit_button')));
      await tester.pumpAndSettle();
      expect(find.text('แก้ไขข้อมูลทริป'), findsOneWidget);

      // Change end odometer to 10040 (40 km) and tap Normal environment chip
      await tester.enterText(
        find.byKey(const ValueKey('edit_end_odo_field')),
        '10040',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('edit_chip_env_NORMAL')));
      await tester.tap(find.byKey(const ValueKey('edit_chip_env_NORMAL')));
      await tester.pumpAndSettle();

      // Save changes
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_save_changes_button')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_save_changes_button')));
      await tester.pumpAndSettle();

      expect(fakeTripRepo.lastEditedTrip, isNotNull);
      expect(fakeTripRepo.lastEditedTrip!.odoDistanceKm, closeTo(40.0, 1e-6));
      expect(fakeTripRepo.lastEditedTrip!.isRaining, isFalse);
      expect(fakeTripRepo.lastEditedTrip!.syncStatus, 'PENDING');
      expect(fakeTripRepo.lastEditedTrip!.exportedAtUtc, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows Soft Warning dialog in Edit Mode on ODO_GPS_MISMATCH with back & save-anyway actions',
        (tester) async {
      final trip = _sampleCompletedTrip(
        id: 't_anom',
        startOdo: 10000,
        endOdo: 10025,
        gpsDistanceKm: 24.0,
      );
      final fakeTripRepo = _FakeTripRepositoryForEdit();
      final fakeHistoryNotifier = _FakeTripHistoryNotifier(
        TripHistoryState(allTrips: [trip], isLoading: false),
      );
      final detailContext = TripDetailContext(
        trip: trip,
        vehicle: DefaultSeedData.omodaC5Ev2026MaxPlus,
        driverLabel: 'พ่อ',
        stats: const TripTelemetryDetailedStats(
          pointCount: 1500,
          okCount: 1500,
          lowAccuracyCount: 0,
          noFixCount: 0,
          accelAvailableCount: 1500,
          hasGpsGapOver60Sec: false,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          child: const TripDetailScreen(tripId: 't_anom'),
          overrides: [
            tripDetailContextProvider('t_anom')
                .overrideWith((ref) async => detailContext),
            tripRepositoryProvider.overrideWithValue(fakeTripRepo),
            tripHistoryProvider.overrideWith(() => fakeHistoryNotifier),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('detail_edit_button')));
      await tester.pumpAndSettle();

      // Enter huge typo odometer: 10000 -> 90001 (80,001 km vs 24 km GPS)
      await tester.enterText(
        find.byKey(const ValueKey('edit_end_odo_field')),
        '90001',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_save_changes_button')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_save_changes_button')));
      await tester.pumpAndSettle();

      // Soft Warning dialog appears
      expect(find.text('ตรวจพบค่าผิดปกติ'), findsOneWidget);
      expect(find.text('ODO_GPS_MISMATCH'), findsAtLeastNWidgets(1));

      // Tap "กลับไปแก้ไข" -> does NOT save
      await tester.tap(find.byKey(const ValueKey('anomaly_dialog_back_button')));
      await tester.pumpAndSettle();
      expect(fakeTripRepo.lastEditedTrip, isNull);

      // Tap save again and choose "บันทึกอยู่ดี" -> saves with ODO_GPS_MISMATCH
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_save_changes_button')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_save_changes_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('anomaly_dialog_save_anyway_button')),
      );
      await tester.pumpAndSettle();

      expect(fakeTripRepo.lastEditedTrip, isNotNull);
      expect(fakeTripRepo.lastEditedTrip!.qualityFlag, 'ODO_GPS_MISMATCH');
    });

    testWidgets('shows Soft Warning dialog in EndTripScreen when LOW_GPS_POINTS (< 60)',
        (tester) async {
      final trip = _sampleCompletedTrip(
        id: 't_end_low',
        status: 'RECORDING',
        gpsDistanceKm: 20.0,
        pointCount: 25,
      );
      final endContext = EndTripContext(
        trip: trip,
        vehicle: DefaultSeedData.omodaC5Ev2026MaxPlus,
        driverDisplayName: 'พ่อ',
        summary: const TripTelemetrySummary(
          pointCount: 25,
          noFixCount: 0,
          lastElapsedSec: 25,
          lastTimestampUtcMs: 1797817845000,
        ),
        hasGpsGapOver60Sec: false,
      );

      await tester.pumpWidget(
        _wrap(
          child: const EndTripScreen(tripId: 't_end_low'),
          overrides: [
            endTripContextProvider('t_end_low')
                .overrideWith((ref) async => endContext),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('end_trip_soc_field')),
        '75',
      );
      await tester.enterText(
        find.byKey(const ValueKey('end_trip_odo_field')),
        '10020',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('save_trip_button')));
      await tester.tap(find.byKey(const ValueKey('save_trip_button')));
      await tester.pumpAndSettle();

      // Soft Warning dialog appears for LOW_GPS_POINTS
      expect(find.text('ตรวจพบค่าผิดปกติ'), findsOneWidget);
      expect(find.textContaining('25 จุด'), findsAtLeastNWidgets(1));

      await tester.tap(find.byKey(const ValueKey('anomaly_dialog_back_button')));
      await tester.pumpAndSettle();
      expect(find.text('ตรวจพบค่าผิดปกติ'), findsNothing);
    });

    testWidgets('reproduces trip 99a07ac0 (gps 0.0012 km, 20 pts, odo 10000->15000): shows Soft Warning dialog and updates quality_flag',
        (tester) async {
      final trip = _sampleCompletedTrip(
        id: '99a07ac0',
        startOdo: 10000,
        endOdo: 10022,
        gpsDistanceKm: 0.0012,
        pointCount: 20,
        qualityFlag: 'VALID',
      );
      final fakeTripRepo = _FakeTripRepositoryForEdit();
      final fakeHistoryNotifier = _FakeTripHistoryNotifier(
        TripHistoryState(allTrips: [trip], isLoading: false),
      );
      final detailContext = TripDetailContext(
        trip: trip,
        vehicle: DefaultSeedData.omodaC5Ev2026MaxPlus,
        driverLabel: 'พ่อ',
        stats: const TripTelemetryDetailedStats(
          pointCount: 20,
          okCount: 20,
          lowAccuracyCount: 0,
          noFixCount: 0,
          accelAvailableCount: 20,
          hasGpsGapOver60Sec: false,
        ),
      );

      await tester.pumpWidget(
        _wrap(
          child: const TripDetailScreen(tripId: '99a07ac0'),
          overrides: [
            tripDetailContextProvider('99a07ac0')
                .overrideWith((ref) async => detailContext),
            tripRepositoryProvider.overrideWithValue(fakeTripRepo),
            tripHistoryProvider.overrideWith(() => fakeHistoryNotifier),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Enter Edit Mode and change endOdoKm from 10022 to 15000
      await tester.tap(find.byKey(const ValueKey('detail_edit_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('edit_end_odo_field')),
        '15000',
      );
      await tester.pumpAndSettle();

      // Tap Save -> Soft Warning Dialog MUST appear with ODO_GPS_MISMATCH & LOW_GPS_POINTS
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_save_changes_button')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_save_changes_button')));
      await tester.pumpAndSettle();

      expect(find.text('ตรวจพบค่าผิดปกติ'), findsOneWidget);
      expect(find.textContaining('5,000 กม.'), findsAtLeastNWidgets(1));
      expect(find.textContaining('20 จุด'), findsAtLeastNWidgets(1));

      // Tap "กลับไปแก้ไข" -> stays in Edit Mode, DB NOT updated
      await tester.tap(find.byKey(const ValueKey('anomaly_dialog_back_button')));
      await tester.pumpAndSettle();
      expect(fakeTripRepo.lastEditedTrip, isNull);
      expect(find.text('แก้ไขข้อมูลทริป'), findsOneWidget);

      // Tap Save again -> choose "บันทึกอยู่ดี" -> updates quality_flag in DB
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_save_changes_button')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_save_changes_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('anomaly_dialog_save_anyway_button')),
      );
      await tester.pumpAndSettle();

      expect(fakeTripRepo.lastEditedTrip, isNotNull);
      expect(
        fakeTripRepo.lastEditedTrip!.qualityFlag,
        'ODO_GPS_MISMATCH,LOW_GPS_POINTS',
      );
      expect(
        fakeTripRepo.lastEditedTrip!.qualityFlags,
        contains('ODO_GPS_MISMATCH'),
      );
      expect(fakeTripRepo.lastEditedTrip!.odoDistanceKm, closeTo(5000.0, 1e-6));
    });
  });

  group('ExportOptionsSheet widget tests', () {
    testWidgets('shows photo count and toggles includePhotos switch', (tester) async {
      final trips = [
        _sampleCompletedTrip(id: 't1'),
        _sampleCompletedTrip(id: 't2'),
      ];

      await tester.pumpWidget(
        _wrap(
          child: Scaffold(
            body: ExportOptionsSheet(
              trips: trips,
              existingPhotoCountOverride: 3,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ส่งออกข้อมูลทริป (.zip)'), findsOneWidget);
      expect(find.textContaining('2 ทริป'), findsOneWidget);
      expect(find.textContaining('มีรูปถ่าย 3 รูป'), findsOneWidget);

      final switchFinder =
          find.byKey(const ValueKey('export_include_photos_switch'));
      expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
      expect(
        find.textContaining('เฉพาะ CSV พร้อมใช้งานใน Python/Pandas'),
        findsOneWidget,
      );
    });
  });
}
