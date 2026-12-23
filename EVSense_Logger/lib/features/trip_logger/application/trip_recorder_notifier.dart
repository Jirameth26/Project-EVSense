import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';

import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/sensors/telemetry_foreground_service.dart';
import 'package:evsense/core/utils/geo_utils.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';

final tripRecorderProvider =
    NotifierProvider<TripRecorderNotifier, TripRecorderState>(
  TripRecorderNotifier.new,
);

class TripRecorderNotifier extends Notifier<TripRecorderState> {
  static const Uuid _uuid = Uuid();

  TripRepository get _tripRepo => ref.read(tripRepositoryProvider);
  TelemetryRepository get _telemetryRepo => ref.read(telemetryRepositoryProvider);

  bool _hasCheckedStartup = false;

  @override
  TripRecorderState build() {
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    ref.onDispose(() {
      FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    });
    return const TripRecorderState();
  }

  /// Checks SQLite and the Android Foreground Service on startup to either:
  /// - re-attach to an already-running foreground service, or
  /// - surface a Crash Recovery prompt if a `'RECORDING'` trip was left open.
  Future<void> checkActiveOrCrashedTrip({bool force = false}) async {
    if (_hasCheckedStartup && !force) return;
    _hasCheckedStartup = true;

    try {
      final activeTrip = await _tripRepo.getActiveRecordingTrip();
      final serviceRunning = await TelemetryForegroundService.isRunning;

      if (activeTrip == null) {
        if (serviceRunning) {
          await TelemetryForegroundService.stop();
        }
        state = const TripRecorderState(phase: TripRecorderPhase.idle);
        return;
      }

      final summary = await _telemetryRepo.getSummary(activeTrip.tripId);
      final computedDistanceKm =
          await _telemetryRepo.computeGpsDistanceKm(activeTrip.tripId);
      final authoritativeDistanceKm = computedDistanceKm > 0
          ? computedDistanceKm
          : (activeTrip.gpsDistanceKm ?? 0.0);
      final startEpochMs = DateTime.tryParse(activeTrip.startTimeUtc)
              ?.toUtc()
              .millisecondsSinceEpoch ??
          DateTime.now().toUtc().millisecondsSinceEpoch;
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final elapsedSec = serviceRunning
          ? ((nowMs - startEpochMs) ~/ 1000).clamp(0, 1 << 30)
          : summary.lastElapsedSec;

      if (serviceRunning) {
        state = TripRecorderState(
          phase: TripRecorderPhase.recording,
          activeTrip: activeTrip,
          elapsedSec: elapsedSec,
          gpsDistanceKm: authoritativeDistanceKm,
          savedPointCount: summary.pointCount,
        );
      } else {
        state = TripRecorderState(
          phase: TripRecorderPhase.crashRecovered,
          recoveredTrip: activeTrip,
          elapsedSec: elapsedSec,
          gpsDistanceKm: authoritativeDistanceKm,
          savedPointCount: summary.pointCount,
        );
      }
    } catch (error) {
      state = state.copyWith(
        errorMessage: 'ไม่สามารถตรวจสอบสถานะทริปค้างได้: $error',
      );
    }
  }

  /// Starts a new trip after verifying Android 14+ Location permission guard.
  Future<bool> startTrip({
    required double startSoc,
    required double startOdoKm,
    String driverId = DefaultSeedData.defaultDriverId,
    String vehicleId = DefaultSeedData.defaultVehicleId,
    String? startPhotoPath,
  }) async {
    if (state.phase == TripRecorderPhase.recording ||
        state.phase == TripRecorderPhase.starting) {
      return false;
    }

    state = state.copyWith(
      phase: TripRecorderPhase.starting,
      clearError: true,
    );

    final permissionError = await _verifyLocationGuard();
    if (permissionError != null) {
      state = state.copyWith(
        phase: TripRecorderPhase.idle,
        errorMessage: permissionError,
      );
      return false;
    }

    final nowLocal = DateTime.now();
    final nowUtc = nowLocal.toUtc();
    final tripId = _uuid.v4();
    final appVersion = await _readAppVersion();
    final deviceModel = await _readDeviceModel();

    final trip = Trip(
      tripId: tripId,
      schemaVersion: '1.0',
      appVersion: appVersion,
      deviceModel: deviceModel,
      driverId: driverId,
      vehicleId: vehicleId,
      startTimeUtc: nowUtc.toIso8601String(),
      timezoneOffsetMin: nowLocal.timeZoneOffset.inMinutes,
      durationSec: 0,
      startSoc: startSoc,
      startOdoKm: startOdoKm,
      gpsDistanceKm: 0.0,
      startPhotoPath: startPhotoPath,
      status: 'RECORDING',
      pointCount: 0,
      syncStatus: 'PENDING',
    );

    try {
      await _tripRepo.insert(trip);

      final result = await TelemetryForegroundService.startForTrip(
        tripId: trip.tripId,
        startEpochMs: nowUtc.millisecondsSinceEpoch,
      );

      if (result is ServiceRequestFailure) {
        await _tripRepo.markAborted(
          tripId: trip.tripId,
          endTimeUtc: DateTime.now().toUtc().toIso8601String(),
          durationSec: 0,
          gpsDistanceKm: 0.0,
          pointCount: 0,
        );
        state = state.copyWith(
          phase: TripRecorderPhase.idle,
          errorMessage: 'ไม่สามารถเปิด Foreground Service ได้: ${result.error}',
        );
        return false;
      }

      state = TripRecorderState(
        phase: TripRecorderPhase.recording,
        activeTrip: trip,
        elapsedSec: 0,
        gpsDistanceKm: 0.0,
        savedPointCount: 0,
        pendingPointCount: 0,
        gpsProviderStatus: GpsProviderStatus.noFix,
      );
      return true;
    } catch (error) {
      state = state.copyWith(
        phase: TripRecorderPhase.idle,
        errorMessage: 'เริ่มบันทึกทริปไม่สำเร็จ: $error',
      );
      return false;
    }
  }

  /// Crash Recovery Option 1: Resume recording into the same `trip_id`.
  Future<bool> resumeRecoveredTrip() async {
    final recovered = state.recoveredTrip;
    if (recovered == null) return false;

    state = state.copyWith(
      phase: TripRecorderPhase.starting,
      clearError: true,
    );

    final permissionError = await _verifyLocationGuard();
    if (permissionError != null) {
      state = state.copyWith(
        phase: TripRecorderPhase.crashRecovered,
        errorMessage: permissionError,
      );
      return false;
    }

    try {
      final summary = await _telemetryRepo.getSummary(recovered.tripId);
      final computedDistanceKm =
          await _telemetryRepo.computeGpsDistanceKm(recovered.tripId);
      final startEpochMs = DateTime.tryParse(recovered.startTimeUtc)
              ?.toUtc()
              .millisecondsSinceEpoch ??
          DateTime.now().toUtc().millisecondsSinceEpoch;
      final gpsDistanceKm = computedDistanceKm > 0
          ? computedDistanceKm
          : (recovered.gpsDistanceKm ?? 0.0);

      final result = await TelemetryForegroundService.startForTrip(
        tripId: recovered.tripId,
        startEpochMs: startEpochMs,
        initialPointCount: summary.pointCount,
        initialGpsDistanceKm: gpsDistanceKm,
        initialLastLat: summary.lastLat,
        initialLastLon: summary.lastLon,
      );

      if (result is ServiceRequestFailure) {
        state = state.copyWith(
          phase: TripRecorderPhase.crashRecovered,
          errorMessage:
              'ไม่สามารถกู้คืน Foreground Service ได้: ${result.error}',
        );
        return false;
      }

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      state = TripRecorderState(
        phase: TripRecorderPhase.recording,
        activeTrip: recovered,
        elapsedSec: ((nowMs - startEpochMs) ~/ 1000).clamp(0, 1 << 30),
        gpsDistanceKm: gpsDistanceKm,
        savedPointCount: summary.pointCount,
        pendingPointCount: 0,
        gpsProviderStatus: GpsProviderStatus.noFix,
      );
      return true;
    } catch (error) {
      state = state.copyWith(
        phase: TripRecorderPhase.crashRecovered,
        errorMessage: 'กู้คืนทริปไม่สำเร็จ: $error',
      );
      return false;
    }
  }

  /// Crash Recovery Option 2: Close recording phase and proceed to End-Trip form.
  Future<String?> finishRecoveredTripForEndForm() async {
    final recovered = state.recoveredTrip;
    if (recovered == null) return null;

    await TelemetryForegroundService.stop();
    final summary = await _telemetryRepo.getSummary(recovered.tripId);
    final computedDistanceKm =
        await _telemetryRepo.computeGpsDistanceKm(recovered.tripId);
    final authoritativeDistanceKm = computedDistanceKm > 0
        ? computedDistanceKm
        : (recovered.gpsDistanceKm ?? state.gpsDistanceKm);
    await _tripRepo.updateRecordingProgress(
      tripId: recovered.tripId,
      pointCount: summary.pointCount,
      gpsDistanceKm: authoritativeDistanceKm,
      durationSec: summary.lastElapsedSec,
    );

    state = const TripRecorderState(phase: TripRecorderPhase.idle);
    return recovered.tripId;
  }

  /// Stops active recording (flushing the final SQLite batch) and returns
  /// the `tripId` so the UI can navigate to the End-Trip form.
  Future<String?> stopTripForEndForm() async {
    final trip = state.activeTrip;
    if (trip == null) return null;

    state = state.copyWith(phase: TripRecorderPhase.stopping, clearError: true);

    await TelemetryForegroundService.stop();

    final summary = await _telemetryRepo.getSummary(trip.tripId);
    final computedDistanceKm =
        await _telemetryRepo.computeGpsDistanceKm(trip.tripId);
    final authoritativeDistanceKm = computedDistanceKm > 0
        ? computedDistanceKm
        : state.gpsDistanceKm;
    final durationSec = summary.lastElapsedSec > 0
        ? summary.lastElapsedSec
        : state.elapsedSec;

    await _tripRepo.updateRecordingProgress(
      tripId: trip.tripId,
      pointCount: summary.pointCount,
      gpsDistanceKm: authoritativeDistanceKm,
      durationSec: durationSec,
    );

    state = const TripRecorderState(phase: TripRecorderPhase.idle);
    return trip.tripId;
  }

  /// Aborts either an active recording trip or a crash-recovered trip.
  Future<void> abortActiveOrRecoveredTrip() async {
    final trip = state.activeTrip ?? state.recoveredTrip;
    if (trip == null) return;

    state = state.copyWith(phase: TripRecorderPhase.stopping, clearError: true);
    await TelemetryForegroundService.stop();

    final summary = await _telemetryRepo.getSummary(trip.tripId);
    final computedDistanceKm =
        await _telemetryRepo.computeGpsDistanceKm(trip.tripId);
    final authoritativeDistanceKm = computedDistanceKm > 0
        ? computedDistanceKm
        : state.gpsDistanceKm;
    await _tripRepo.markAborted(
      tripId: trip.tripId,
      endTimeUtc: DateTime.now().toUtc().toIso8601String(),
      durationSec: summary.lastElapsedSec > 0
          ? summary.lastElapsedSec
          : state.elapsedSec,
      gpsDistanceKm: authoritativeDistanceKm,
      pointCount: summary.pointCount,
    );

    state = const TripRecorderState(phase: TripRecorderPhase.idle);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void _onTaskData(Object data) {
    if (data is! Map<Object?, Object?>) return;
    final previousStatus = state.gpsProviderStatus;
    final nextState = state.applyTaskData(data);
    if (identical(nextState, state)) return;

    if (nextState.gpsProviderStatus != previousStatus) {
      debugPrint(
        '[EVSense HUD] GPS status changed: $previousStatus -> '
        '${nextState.gpsProviderStatus} '
        '(acc=${nextState.accuracyM?.toStringAsFixed(1) ?? '-'}m, '
        'speed=${nextState.speedKmh?.toStringAsFixed(1) ?? '-'}km/h, '
        'dist=${nextState.gpsDistanceKm.toStringAsFixed(3)}km)',
      );
    }

    state = nextState;
  }

  /// Android 14+ Foreground Service Location Guard (Section 3.2 Module 1).
  Future<String?> _verifyLocationGuard() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return 'กรุณาเปิดบริการตำแหน่ง (GPS / Location) บนเครื่องก่อนเริ่มบันทึกทริป';
    }

    final permission = await Geolocator.checkPermission();
    final hasLocationPermission = permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
    if (!hasLocationPermission) {
      return 'ยังไม่ได้รับสิทธิ์ตำแหน่ง (Location) กรุณาอนุญาตสิทธิ์ก่อนเริ่มบันทึกทริปเพื่อป้องกันระบบหยุดทำงานบน Android 14+';
    }
    return null;
  }

  Future<String> _readAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return '1.0.0+1';
    }
  }

  Future<String> _readDeviceModel() async {
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final android = await plugin.androidInfo;
        return '${android.manufacturer} ${android.model}'.trim();
      }
      return Platform.operatingSystem;
    } catch (_) {
      return 'Unknown Android';
    }
  }
}
