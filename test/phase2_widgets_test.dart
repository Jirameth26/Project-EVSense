import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/app_theme.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/utils/geo_utils.dart';
import 'package:evsense/core/widgets/hold_to_confirm_button.dart';
import 'package:evsense/features/permissions/application/permission_guard_notifier.dart';
import 'package:evsense/features/permissions/presentation/permissions_screen.dart';
import 'package:evsense/features/profile/application/profile_notifier.dart';
import 'package:evsense/features/trip_logger/application/end_trip_preferences_service.dart';
import 'package:evsense/features/trip_logger/application/gps_readiness_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';
import 'package:evsense/features/trip_logger/presentation/end_trip_screen.dart';
import 'package:evsense/features/trip_logger/presentation/home_pre_trip_screen.dart';
import 'package:evsense/features/trip_logger/presentation/recording_hud_screen.dart';

class _FakeTripRecorderNotifier extends TripRecorderNotifier {
  _FakeTripRecorderNotifier(this._initialState);

  final TripRecorderState _initialState;

  @override
  TripRecorderState build() => _initialState;

  @override
  Future<void> checkActiveOrCrashedTrip({bool force = false}) async {}
}

class _FakePermissionGuardNotifier extends PermissionGuardNotifier {
  @override
  PermissionGuardState build() => const PermissionGuardState(
        locationWhenInUseGranted: true,
        locationAlwaysGranted: false,
        notificationGranted: true,
        batteryOptimizationIgnored: false,
        androidSdkInt: 30,
        deviceManufacturer: 'realme',
        detectedOem: OemBrand.realmeOppo,
      );

  @override
  Future<void> refreshStatus() async {}
}

class _FakeGpsReadinessNotifier extends GpsReadinessNotifier {
  @override
  GpsReadinessState build() => const GpsReadinessState(
        status: GpsReadinessStatus.ready,
        accuracyM: 8.5,
      );

  @override
  Future<void> startMonitoring() async {}

  @override
  Future<void> stopMonitoring() async {}
}

class _FakeProfileNotifier extends ProfileNotifier {
  _FakeProfileNotifier(this._initial);

  final ProfileState _initial;

  @override
  ProfileState build() => _initial;

  @override
  Future<void> load({bool force = false}) async {}
}

class _FakeEndTripPreferencesService extends EndTripPreferencesService {
  const _FakeEndTripPreferencesService(this._prefs);

  final EndTripChipPrefs _prefs;

  @override
  Future<EndTripChipPrefs> load() async => _prefs;

  @override
  Future<void> save(EndTripChipPrefs values) async {}
}

Trip _sampleTrip() => const Trip(
      tripId: 'trip-test-123456',
      appVersion: '1.0.0+1',
      deviceModel: 'realme RMX2103',
      driverId: 'D01',
      vehicleId: DefaultSeedData.defaultVehicleId,
      startTimeUtc: '2026-12-21T01:30:00Z',
      timezoneOffsetMin: 420,
      durationSec: 1245,
      startSoc: 82.0,
      startOdoKm: 12450.0,
      gpsDistanceKm: 24.8,
      status: 'RECORDING',
      pointCount: 1200,
    );

EndTripContext _sampleEndTripContext() => EndTripContext(
      trip: _sampleTrip(),
      vehicle: DefaultSeedData.omodaC5Ev2026MaxPlus,
      driverDisplayName: 'พ่อ',
      summary: const TripTelemetrySummary(
        pointCount: 1200,
        noFixCount: 4,
        lastElapsedSec: 1245,
        lastTimestampUtcMs: 1797817845000,
      ),
      hasGpsGapOver60Sec: false,
    );

Widget _wrapScreen({
  required Widget child,
  List<Override> overrides = const [],
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: child,
      ),
    ),
  );
}

Color? _chipBackgroundColor(WidgetTester tester, Key key) {
  final material = tester.widget<Material>(
    find.descendant(of: find.byKey(key), matching: find.byType(Material)),
  );
  return material.color;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('HoldToConfirmButton', () {
    testWidgets('does not trigger on short tap, triggers after 2-second hold', (
      tester,
    ) async {
      var confirmedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Center(
              child: HoldToConfirmButton(
                label: 'หยุดบันทึกและปิดทริป',
                onConfirmed: () => confirmedCount++,
              ),
            ),
          ),
        ),
      );

      // Short tap (500ms) must NOT trigger.
      final gesture1 = await tester.startGesture(
        tester.getCenter(find.byType(HoldToConfirmButton)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 500));
      await gesture1.up();
      await tester.pumpAndSettle();
      expect(confirmedCount, 0);

      // Full 2-second hold MUST trigger.
      final gesture2 = await tester.startGesture(
        tester.getCenter(find.byType(HoldToConfirmButton)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 2100));
      await gesture2.up();
      await tester.pumpAndSettle();
      expect(confirmedCount, 1);
    });
  });

  group('Pre-Trip Driver nickname editing & latest odometer hint', () {
    testWidgets('edits D01 nickname to พ่อ and displays latest odometer hint', (
      tester,
    ) async {
      final initialProfile = ProfileState(
        drivers: const [
          Driver(
            driverId: 'D01',
            displayName: 'D01 (ผู้ขับหลัก)',
            createdAtUtc: '2026-12-21T00:00:00Z',
          ),
        ],
        selectedDriverId: 'D01',
      );

      await tester.pumpWidget(
        _wrapScreen(
          overrides: [
            tripRecorderProvider.overrideWith(
              () => _FakeTripRecorderNotifier(const TripRecorderState()),
            ),
            permissionGuardProvider.overrideWith(
              _FakePermissionGuardNotifier.new,
            ),
            gpsReadinessProvider.overrideWith(_FakeGpsReadinessNotifier.new),
            profileProvider.overrideWith(
              () => _FakeProfileNotifier(initialProfile),
            ),
            latestOdometerProvider(DefaultSeedData.defaultVehicleId)
                .overrideWith((ref) async => 12475.0),
          ],
          child: const HomePreTripScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Initially shows D01, latest odometer hint, dynamic hintText, and clean subtitle.
      expect(find.text('ผู้ขับ: D01'), findsOneWidget);
      expect(find.text('กรอก % แบตและเลขไมล์จากหน้าจอรถ'), findsOneWidget);
      expect(find.text('เลขไมล์ทริปล่าสุด: 12,475 กม.'), findsOneWidget);
      expect(find.text('เช่น 12475'), findsOneWidget);
      expect(find.text('เริ่มบันทึกทริป'), findsOneWidget);

      // Open driver sheet and edit D01's nickname.
      await tester.tap(find.byKey(const ValueKey('driver_selector_chip')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('edit_driver_D01')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('rename_driver_field')),
        'พ่อ',
      );
      await tester.tap(
        find.byKey(const ValueKey('save_driver_nickname_button')),
      );
      await tester.pumpAndSettle();

      // Dismiss bottom sheet and verify nickname is shown on Pre-Trip screen.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.text('ผู้ขับ: พ่อ'), findsOneWidget);
    });

    testWidgets(
      'clears Pre-Trip validation errors immediately when valid values are typed',
      (tester) async {
        await tester.pumpWidget(
          _wrapScreen(
            overrides: [
              tripRecorderProvider.overrideWith(
                () => _FakeTripRecorderNotifier(const TripRecorderState()),
              ),
              permissionGuardProvider.overrideWith(
                _FakePermissionGuardNotifier.new,
              ),
              gpsReadinessProvider.overrideWith(_FakeGpsReadinessNotifier.new),
              latestOdometerProvider(DefaultSeedData.defaultVehicleId)
                  .overrideWith((ref) async => null),
            ],
            child: const HomePreTripScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Tap start button with empty fields to trigger red validation errors.
        final startBtn = find.byKey(const ValueKey('start_trip_button'));
        await tester.ensureVisible(startBtn);
        await tester.tap(startBtn);
        await tester.pumpAndSettle();

        expect(find.text('กรุณากรอก% แบตเริ่มต้น'), findsOneWidget);
        expect(find.text('กรุณากรอกเลขไมล์เริ่มต้น'), findsOneWidget);

        // Typing valid values must immediately clear both error messages.
        await tester.ensureVisible(
          find.byKey(const ValueKey('pre_trip_soc_field')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('pre_trip_soc_field')),
          '80',
        );
        await tester.enterText(
          find.byKey(const ValueKey('pre_trip_odo_field')),
          '12500',
        );
        await tester.pumpAndSettle();

        expect(find.text('กรุณากรอก% แบตเริ่มต้น'), findsNothing);
        expect(find.text('กรุณากรอกเลขไมล์เริ่มต้น'), findsNothing);
      },
    );
  });

  group('EndTripScreen validation, 1-Tap Chips colors, Normal toggle & prefs', () {
    testWidgets(
      'shows dynamic hints and clears validation errors immediately on valid input',
      (tester) async {
        final ctx = _sampleEndTripContext(); // startSoc: 82, startOdo: 12450
        await tester.pumpWidget(
          _wrapScreen(
            overrides: [
              endTripContextProvider(ctx.trip.tripId).overrideWith(
                (ref) async => ctx,
              ),
            ],
            child: EndTripScreen(tripId: ctx.trip.tripId),
          ),
        );
        await tester.pumpAndSettle();

        // Dynamic hints: 82 - 10 = 72, 12450 + 20 = 12470 (no commas, no .0).
        expect(find.text('เช่น 72'), findsOneWidget);
        expect(find.text('เช่น 12470'), findsOneWidget);

        // Tap Save with empty fields to trigger validation errors.
        final saveBtn = find.byKey(const ValueKey('save_trip_button'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.text('กรุณากรอก% แบตปลายทาง'), findsOneWidget);
        expect(find.text('กรุณากรอกเลขไมล์ปลายทาง'), findsOneWidget);

        // Typing valid values must immediately clear both error messages.
        await tester.ensureVisible(
          find.byKey(const ValueKey('end_trip_soc_field')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('end_trip_soc_field')),
          '72',
        );
        await tester.enterText(
          find.byKey(const ValueKey('end_trip_odo_field')),
          '12470',
        );
        await tester.pumpAndSettle();

        expect(find.text('กรุณากรอก% แบตปลายทาง'), findsNothing);
        expect(find.text('กรุณากรอกเลขไมล์ปลายทาง'), findsNothing);

        // Entering endOdo <= startOdo still shows the error immediately.
        await tester.enterText(
          find.byKey(const ValueKey('end_trip_odo_field')),
          '12400',
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('เลขไมล์ปลายทางต้องมากกว่าเลขไมล์เริ่มต้น'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'uses Eco/Normal/Sport colors, Normal env auto-toggle, and CHARGED_MID_TRIP action',
      (tester) async {
        final ctx = _sampleEndTripContext();
        await tester.pumpWidget(
          _wrapScreen(
            overrides: [
              endTripContextProvider(ctx.trip.tripId).overrideWith(
                (ref) async => ctx,
              ),
              endTripPreferencesServiceProvider.overrideWithValue(
                const _FakeEndTripPreferencesService(EndTripChipPrefs()),
              ),
            ],
            child: EndTripScreen(tripId: ctx.trip.tripId),
          ),
        );
        await tester.pumpAndSettle();

        // Check formatted start reference & driver nickname.
        expect(find.textContaining('ผู้ขับ: พ่อ'), findsOneWidget);
        expect(find.text('เริ่มต้น: 82% • 12,450 กม.'), findsOneWidget);

        // Default drive mode is Eco (green), default env is ปกติ (blue).
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_drive_ECO')),
          AppColors.primarySurface,
        );
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_NORMAL')),
          AppColors.secondarySurface,
        );

        // Switch to Normal (blue) then Sport (red).
        await tester.ensureVisible(
          find.byKey(const ValueKey('chip_drive_NORMAL')),
        );
        await tester.tap(find.byKey(const ValueKey('chip_drive_NORMAL')));
        await tester.pumpAndSettle();
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_drive_NORMAL')),
          AppColors.secondarySurface,
        );

        await tester.tap(find.byKey(const ValueKey('chip_drive_SPORT')));
        await tester.pumpAndSettle();
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_drive_SPORT')),
          AppColors.dangerSurface,
        );

        // Environment auto-toggle: selecting ฝนตก clears ปกติ.
        await tester.ensureVisible(find.byKey(const ValueKey('chip_env_RAIN')));
        await tester.tap(find.byKey(const ValueKey('chip_env_RAIN')));
        await tester.pumpAndSettle();
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_RAIN')),
          AppColors.secondarySurface,
        );
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_NORMAL')),
          AppColors.surface,
        );

        // Tapping ปกติ clears special conditions and selects ปกติ again.
        await tester.tap(find.byKey(const ValueKey('chip_env_NORMAL')));
        await tester.pumpAndSettle();
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_NORMAL')),
          AppColors.secondarySurface,
        );
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_RAIN')),
          AppColors.surface,
        );

        // Enter endSoc > startSoc to verify CHARGED_MID_TRIP action.
        await tester.ensureVisible(
          find.byKey(const ValueKey('end_trip_soc_field')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('end_trip_soc_field')),
          '95',
        );
        await tester.enterText(
          find.byKey(const ValueKey('end_trip_odo_field')),
          '12480',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('save_charged_mid_trip_button')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'restores persisted drive/AC/passengers while always resetting environment to ปกติ',
      (tester) async {
        final lowSocTrip = const Trip(
          tripId: 'trip-low-soc',
          appVersion: '1.0.0+1',
          deviceModel: 'realme RMX2103',
          driverId: 'D01',
          vehicleId: DefaultSeedData.defaultVehicleId,
          startTimeUtc: '2026-12-21T01:30:00Z',
          timezoneOffsetMin: 420,
          durationSec: 600,
          startSoc: 5.0, // 5 - 10 clamps to 0
          startOdoKm: 10000.0, // 10000 + 20 = 10020
          gpsDistanceKm: 18.0,
          status: 'RECORDING',
          pointCount: 600,
        );
        final ctx = EndTripContext(
          trip: lowSocTrip,
          vehicle: DefaultSeedData.omodaC5Ev2026MaxPlus,
          driverDisplayName: 'พ่อ',
          summary: const TripTelemetrySummary(
            pointCount: 600,
            noFixCount: 0,
            lastElapsedSec: 600,
            lastTimestampUtcMs: 1797817845000,
          ),
          hasGpsGapOver60Sec: false,
        );

        await tester.pumpWidget(
          _wrapScreen(
            overrides: [
              endTripContextProvider(ctx.trip.tripId).overrideWith(
                (ref) async => ctx,
              ),
              endTripPreferencesServiceProvider.overrideWithValue(
                const _FakeEndTripPreferencesService(
                  EndTripChipPrefs(
                    driveMode: 'SPORT',
                    acSetting: 'COLD',
                    passengers: 5,
                  ),
                ),
              ),
            ],
            child: EndTripScreen(tripId: ctx.trip.tripId),
          ),
        );
        await tester.pumpAndSettle();

        // Clamped SoC hint (5 - 10 -> 0) and Odo hint (10000 + 20 -> 10020).
        expect(find.text('เช่น 0'), findsOneWidget);
        expect(find.text('เช่น 10020'), findsOneWidget);

        // Persisted 3 categories are restored.
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_drive_SPORT')),
          AppColors.dangerSurface,
        );
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_ac_COLD')),
          AppColors.secondarySurface,
        );
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_pax_5')),
          AppColors.secondarySurface,
        );

        // Environment ALWAYS resets to ปกติ on every new trip.
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_NORMAL')),
          AppColors.secondarySurface,
        );
        expect(
          _chipBackgroundColor(tester, const ValueKey('chip_env_RAIN')),
          AppColors.surface,
        );
      },
    );
  });

  group('Responsive layout without RenderFlex overflow', () {
    final viewports = <String, Size>{
      'compact_360dp': const Size(360, 640),
      'landscape_800x400': const Size(800, 400),
    };

    for (final entry in viewports.entries) {
      testWidgets(
        'RecordingHudScreen renders cleanly on ${entry.key} with 1.6x text scale',
        (tester) async {
          tester.view.physicalSize = entry.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final activeState = TripRecorderState(
            phase: TripRecorderPhase.recording,
            activeTrip: _sampleTrip(),
            elapsedSec: 3665,
            gpsDistanceKm: 24.85,
            savedPointCount: 3600,
            pendingPointCount: 4,
            gpsProviderStatus: GpsProviderStatus.ok,
            accuracyM: 6.2,
            speedMs: 18.5,
            accelMagRms: 0.412,
            isGyroAvailable: true,
          );

          await tester.pumpWidget(
            _wrapScreen(
              textScale: 1.6,
              overrides: [
                tripRecorderProvider.overrideWith(
                  () => _FakeTripRecorderNotifier(activeState),
                ),
                profileProvider.overrideWith(
                  () => _FakeProfileNotifier(
                    const ProfileState(
                      drivers: [
                        Driver(
                          driverId: 'D01',
                          displayName: 'พ่อ',
                          createdAtUtc: '2026-12-21T00:00:00Z',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              child: const RecordingHudScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('กำลังบันทึกทริป'), findsOneWidget);
          expect(find.text('REC'), findsOneWidget);
          expect(find.text('ผู้ขับ: พ่อ'), findsOneWidget);
          expect(find.text('เริ่ม 82% • 12,450 กม.'), findsOneWidget);
          expect(find.text('แรงสั่นสะเทือน'), findsOneWidget);
          expect(find.text('บันทึกข้อมูลแล้ว'), findsOneWidget);
          expect(find.text('01:01:05'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('hud_hold_stop_button')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'HomePreTripScreen renders cleanly on ${entry.key} with 1.6x text scale',
        (tester) async {
          tester.view.physicalSize = entry.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            _wrapScreen(
              textScale: 1.6,
              overrides: [
                tripRecorderProvider.overrideWith(
                  () => _FakeTripRecorderNotifier(
                    TripRecorderState(
                      phase: TripRecorderPhase.crashRecovered,
                      recoveredTrip: _sampleTrip(),
                      savedPointCount: 420,
                      gpsDistanceKm: 8.5,
                    ),
                  ),
                ),
                permissionGuardProvider.overrideWith(
                  _FakePermissionGuardNotifier.new,
                ),
                gpsReadinessProvider.overrideWith(
                  _FakeGpsReadinessNotifier.new,
                ),
                latestOdometerProvider(DefaultSeedData.defaultVehicleId)
                    .overrideWith((ref) async => 12450.0),
              ],
              child: const HomePreTripScreen(),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('Crash Recovery'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'PermissionsScreen renders cleanly on ${entry.key} with 1.6x text scale',
        (tester) async {
          tester.view.physicalSize = entry.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            _wrapScreen(
              textScale: 1.6,
              overrides: [
                permissionGuardProvider.overrideWith(
                  _FakePermissionGuardNotifier.new,
                ),
              ],
              child: const PermissionsScreen(),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('realme / OPPO'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'EndTripScreen renders cleanly on ${entry.key} with 1.6x text scale',
        (tester) async {
          tester.view.physicalSize = entry.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final ctx = _sampleEndTripContext();
          await tester.pumpWidget(
            _wrapScreen(
              textScale: 1.6,
              overrides: [
                endTripContextProvider(ctx.trip.tripId).overrideWith(
                  (ref) async => ctx,
                ),
              ],
              child: EndTripScreen(tripId: ctx.trip.tripId),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('บริบทการขับขี่ (1-Tap Chips)'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
