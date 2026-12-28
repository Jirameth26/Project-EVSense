import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/models/telemetry_point.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/sensors/accel_window_accumulator.dart';
import 'package:evsense/core/sensors/gps_stall_watchdog.dart';
import 'package:evsense/core/sensors/idle_detector.dart';
import 'package:evsense/core/sensors/telemetry_buffer.dart';
import 'package:evsense/core/utils/geo_utils.dart';

/// SharedPreferences keys used to pass active trip state into the
/// `flutter_foreground_task` background isolate.
abstract final class TelemetryServiceKeys {
  static const String tripId = 'evsense_active_trip_id';
  static const String startEpochMs = 'evsense_start_epoch_ms';
  static const String initialPointCount = 'evsense_initial_point_count';
  static const String initialGpsDistanceKm = 'evsense_initial_gps_distance_km';
  static const String initialLastLat = 'evsense_initial_last_lat';
  static const String initialLastLon = 'evsense_initial_last_lon';
}

/// Top-level callback required by `flutter_foreground_task` to boot the
/// background isolate.
@pragma('vm:entry-point')
void startTelemetryCallback() {
  FlutterForegroundTask.setTaskHandler(TelemetryTaskHandler());
}

/// Background isolate handler that records GPS + UserAccelerometer at 1 Hz,
/// flushes batches to SQLite every 5 seconds, and monitors 10-minute idle state.
class TelemetryTaskHandler extends TaskHandler {
  static const int _gpsStaleThresholdMs = 5000;
  static const int _gpsFallbackTimeoutSec = 5;
  static const int _batchFlushSeconds = 5;

  late final TripRepository _tripRepo;
  late final TelemetryRepository _telemetryRepo;

  String? _tripId;
  int _startEpochMs = 0;
  int _savedPointCount = 0;
  double _gpsDistanceKm = 0.0;
  double? _lastValidLat;
  double? _lastValidLon;
  int? _lastValidGpsMs;

  Position? _latestPosition;
  int _latestPositionReceivedMs = 0;
  bool _hasReceivedStreamFix = false;
  bool _usingForceLocationManager = false;
  bool _isPollingCurrentPosition = false;
  Timer? _gpsFallbackTimer;

  AccelWindowAccumulator? _accelAccumulator;
  late final GpsStallWatchdog _gpsWatchdog;
  late final IdleDetector _idleDetector;
  late final TelemetryBuffer _buffer;

  StreamSubscription<Position>? _gpsSubscription;
  StreamSubscription<UserAccelerometerEvent>? _accelSubscription;

  int _tickCounter = 0;
  int _lastElapsedSec = 0;
  int? _lastFlushUtcMs;
  bool _isStopping = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    debugPrint('[EVSense Telemetry] onStart(starter: $starter)');
    final dbHelper = DatabaseHelper.instance;
    await dbHelper.database;
    _tripRepo = TripRepository(dbHelper);
    _telemetryRepo = TelemetryRepository(dbHelper);

    _gpsWatchdog = GpsStallWatchdog();
    _idleDetector = IdleDetector(
      speedThresholdKmh: 1.0,
      idleDurationSec: 600,
    );
    _buffer = TelemetryBuffer(
      batchSize: _batchFlushSeconds,
      onFlush: _flushBatchToSqlite,
    );

    await _restoreTripContext();
    if (_tripId == null) {
      debugPrint(
        '[EVSense Telemetry] No active trip_id found in prefs or SQLite; skipping sensor start.',
      );
      return;
    }

    debugPrint(
      '[EVSense Telemetry] Active trip=$_tripId savedPoints=$_savedPointCount '
      'initialDist=${_gpsDistanceKm.toStringAsFixed(3)}km',
    );

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _accelAccumulator = AccelWindowAccumulator(
      startedAtMs: nowMs,
      fallbackTimeoutMs: 3000,
    );

    await _seedLastKnownPosition();
    _startGpsStream(forceLocationManager: false);
    _scheduleGpsFallbackCheck();
    _startAccelStream();
  }

  Future<void> _restoreTripContext() async {
    final storedTripId = await FlutterForegroundTask.getData<String>(
      key: TelemetryServiceKeys.tripId,
    );

    String? resolvedTripId =
        (storedTripId != null && storedTripId.isNotEmpty) ? storedTripId : null;
    int? prefStartEpochMs;
    int prefPointCount = 0;
    double prefGpsDistanceKm = 0.0;
    double? prefLastLat;
    double? prefLastLon;

    if (resolvedTripId != null) {
      prefStartEpochMs = await FlutterForegroundTask.getData<int>(
        key: TelemetryServiceKeys.startEpochMs,
      );
      prefPointCount = await FlutterForegroundTask.getData<int>(
            key: TelemetryServiceKeys.initialPointCount,
          ) ??
          0;
      prefGpsDistanceKm = await FlutterForegroundTask.getData<double>(
            key: TelemetryServiceKeys.initialGpsDistanceKm,
          ) ??
          0.0;
      prefLastLat = await FlutterForegroundTask.getData<double>(
        key: TelemetryServiceKeys.initialLastLat,
      );
      prefLastLon = await FlutterForegroundTask.getData<double>(
        key: TelemetryServiceKeys.initialLastLon,
      );
    }

    // Always reconcile with SQLite so that if Android restarts the foreground
    // service while the screen is off, we never reset distance/point counts
    // back to stale initial SharedPreferences values (e.g. 0.0 km).
    final dbTrip = resolvedTripId != null
        ? await _tripRepo.getById(resolvedTripId)
        : await _tripRepo.getActiveRecordingTrip();

    if (resolvedTripId == null && dbTrip == null) return;

    final effectiveTripId = resolvedTripId ?? dbTrip!.tripId;
    final summary = await _telemetryRepo.getSummary(effectiveTripId);
    final computedDistanceKm =
        await _telemetryRepo.computeGpsDistanceKm(effectiveTripId);

    _tripId = effectiveTripId;
    _startEpochMs = prefStartEpochMs ??
        DateTime.tryParse(dbTrip?.startTimeUtc ?? '')
            ?.toUtc()
            .millisecondsSinceEpoch ??
        DateTime.now().toUtc().millisecondsSinceEpoch;
    _savedPointCount = math.max(prefPointCount, summary.pointCount);
    _gpsDistanceKm = math.max(
      prefGpsDistanceKm,
      math.max(dbTrip?.gpsDistanceKm ?? 0.0, computedDistanceKm),
    );
    _lastValidLat = summary.lastLat ?? prefLastLat;
    _lastValidLon = summary.lastLon ?? prefLastLon;
    _lastValidGpsMs = summary.lastTimestampUtcMs;
  }

  Future<void> _seedLastKnownPosition() async {
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown == null) {
        debugPrint('[EVSense GPS] getLastKnownPosition() returned null');
        return;
      }

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final acceptable = GpsStallWatchdog.isAcceptableSeedPosition(
        positionTimestamp: lastKnown.timestamp,
        nowUtcMs: nowMs,
        accuracyM: lastKnown.accuracy,
      );
      if (acceptable) {
        _recordIncomingPosition(lastKnown, source: 'lastKnown');
      } else {
        final ageSec =
            (nowMs - lastKnown.timestamp.toUtc().millisecondsSinceEpoch) ~/
                1000;
        debugPrint(
          '[EVSense GPS] Ignored stale/low-accuracy lastKnown fix '
          '(age=${ageSec}s, acc=${lastKnown.accuracy.toStringAsFixed(1)}m)',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[EVSense GPS] getLastKnownPosition() failed: $error\n$stackTrace',
      );
    }
  }

  void _startGpsStream({required bool forceLocationManager}) {
    _usingForceLocationManager = forceLocationManager;
    final providerLabel =
        forceLocationManager ? 'LocationManager(fallback)' : 'FusedLocation';
    debugPrint(
      '[EVSense GPS] Starting position stream ($providerLabel, accuracy: high, interval: 1s)',
    );

    final locationSettings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      forceLocationManager: forceLocationManager,
    );

    _gpsSubscription?.cancel();
    _gpsSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      (Position position) {
        _hasReceivedStreamFix = true;
        _gpsFallbackTimer?.cancel();
        _gpsFallbackTimer = null;
        _recordIncomingPosition(position, source: providerLabel);
      },
      onError: (Object error, StackTrace stackTrace) {
        debugPrint(
          '[EVSense GPS] Stream error ($providerLabel): $error\n$stackTrace',
        );
        if (!forceLocationManager && !_isStopping) {
          debugPrint(
            '[EVSense GPS] Switching immediately to forceLocationManager: true after stream error',
          );
          _gpsFallbackTimer?.cancel();
          _gpsFallbackTimer = null;
          _startGpsStream(forceLocationManager: true);
        }
      },
      cancelOnError: false,
    );
  }

  void _scheduleGpsFallbackCheck() {
    _gpsFallbackTimer?.cancel();
    _gpsFallbackTimer = Timer(
      const Duration(seconds: _gpsFallbackTimeoutSec),
      () {
        if (_isStopping || _hasReceivedStreamFix) return;
        debugPrint(
          '[EVSense GPS] No position received from primary stream after '
          '${_gpsFallbackTimeoutSec}s -> switching to forceLocationManager: true '
          'and polling getCurrentPosition()',
        );
        _startGpsStream(forceLocationManager: true);
        unawaited(_pollCurrentPositionFallback());
      },
    );
  }

  Future<void> _pollCurrentPositionFallback() async {
    if (_isStopping || _isPollingCurrentPosition) return;
    _isPollingCurrentPosition = true;
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          forceLocationManager: _usingForceLocationManager,
          timeLimit: const Duration(seconds: 4),
        ),
      );
      _recordIncomingPosition(
        position,
        source: _usingForceLocationManager
            ? 'getCurrentPosition(LocationManager)'
            : 'getCurrentPosition(Fused)',
      );
    } catch (error) {
      debugPrint('[EVSense GPS] getCurrentPosition fallback error: $error');
    } finally {
      _isPollingCurrentPosition = false;
    }
  }

  void _recordIncomingPosition(Position position, {required String source}) {
    _latestPosition = position;
    _latestPositionReceivedMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _gpsWatchdog.recordFreshFix();
    debugPrint(
      '[EVSense GPS] Fix from $source: '
      'lat=${position.latitude.toStringAsFixed(6)}, '
      'lon=${position.longitude.toStringAsFixed(6)}, '
      'acc=${position.accuracy.toStringAsFixed(1)}m, '
      'speed=${position.speed.toStringAsFixed(2)}m/s',
    );
  }

  void _startAccelStream() {
    try {
      _accelSubscription = userAccelerometerEventStream(
        samplingPeriod: SensorInterval.normalInterval,
      ).listen(
        (UserAccelerometerEvent event) {
          _accelAccumulator?.addSample(event.x, event.y, event.z);
        },
        onError: (Object error) {
          // Gyro-Safe Fallback: mark unavailable and continue GPS logging.
          debugPrint(
            '[EVSense Accel] UserAccelerometer error (falling back to NULL): $error',
          );
          _accelAccumulator?.markStreamError();
        },
        cancelOnError: true,
      );
    } catch (error) {
      debugPrint(
        '[EVSense Accel] UserAccelerometer unavailable (falling back to NULL): $error',
      );
      _accelAccumulator?.markStreamError();
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    if (_isStopping || _tripId == null) return;
    unawaited(_handleOneHzTick());
  }

  Future<void> _handleOneHzTick() async {
    final tripId = _tripId;
    if (tripId == null || _isStopping) return;

    _tickCounter++;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final elapsedSec = math.max(0, (nowMs - _startEpochMs) ~/ 1000);
    _lastElapsedSec = elapsedSec;

    final pos = _latestPosition;
    final hasFreshFix = pos != null &&
        (nowMs - _latestPositionReceivedMs) <= _gpsStaleThresholdMs;

    // Mid-trip GPS stall recovery (handles OEM background throttling such as
    // ColorOS pausing FusedLocationProvider while the screen is off).
    switch (_gpsWatchdog.onTick(hasFreshFix: hasFreshFix)) {
      case GpsWatchdogAction.restartWithLocationManager:
        debugPrint(
          '[EVSense GPS] Mid-trip GPS stall detected '
          '(${_gpsWatchdog.consecutiveStaleTicks}s without fix) -> '
          'restarting stream with forceLocationManager: true and polling',
        );
        _gpsFallbackTimer?.cancel();
        _gpsFallbackTimer = null;
        _startGpsStream(forceLocationManager: true);
        unawaited(_pollCurrentPositionFallback());
      case GpsWatchdogAction.pollCurrentPosition:
        unawaited(_pollCurrentPositionFallback());
      case GpsWatchdogAction.none:
        break;
    }

    final validAccuracy =
        hasFreshFix && pos.accuracy.isFinite && pos.accuracy >= 0
            ? pos.accuracy
            : null;
    final gpsStatus = GeoUtils.classifyGpsStatus(
      hasFix: hasFreshFix,
      accuracyM: validAccuracy,
    );

    double? lat;
    double? lon;
    double? speedMs;
    double? bearingDeg;
    double? altitudeM;
    double? accuracyM;
    double? speedAccuracyMs;

    if (hasFreshFix) {
      lat = pos.latitude;
      lon = pos.longitude;
      speedMs = pos.speed.isFinite && pos.speed >= 0 ? pos.speed : null;
      bearingDeg = pos.heading.isFinite && pos.heading >= 0 ? pos.heading : null;
      altitudeM = pos.altitude.isFinite ? pos.altitude : null;
      accuracyM = validAccuracy;
      speedAccuracyMs =
          pos.speedAccuracy.isFinite && pos.speedAccuracy >= 0
              ? pos.speedAccuracy
              : null;

      if (_lastValidLat == null || _lastValidLon == null) {
        if (accuracyM == null ||
            accuracyM <= GeoUtils.maxDistanceAccuracyMeters) {
          _lastValidLat = lat;
          _lastValidLon = lon;
          _lastValidGpsMs = nowMs;
        }
      } else if (lat != _lastValidLat || lon != _lastValidLon) {
        final deltaMeters = GeoUtils.haversineDistanceMeters(
          lat1: _lastValidLat!,
          lon1: _lastValidLon!,
          lat2: lat,
          lon2: lon,
        );
        final deltaSec = _lastValidGpsMs == null
            ? 1
            : math.max(1, (nowMs - _lastValidGpsMs!) ~/ 1000);
        if (GeoUtils.isTeleportSpike(
          deltaMeters: deltaMeters,
          elapsedDeltaSec: deltaSec,
        )) {
          _lastValidLat = lat;
          _lastValidLon = lon;
          _lastValidGpsMs = nowMs;
        } else if (GeoUtils.shouldAccumulateDistance(
          accuracyM: accuracyM,
          deltaMeters: deltaMeters,
          elapsedDeltaSec: deltaSec,
          speedMs: speedMs,
        )) {
          _gpsDistanceKm += deltaMeters / 1000.0;
          _lastValidLat = lat;
          _lastValidLon = lon;
          _lastValidGpsMs = nowMs;
        }
      }
    }

    final accel = _accelAccumulator?.takeWindowSnapshot(nowMs) ??
        AccelWindowSnapshot.unavailable;

    final point = TelemetryPoint(
      tripId: tripId,
      timestampUtcMs: nowMs,
      elapsedSec: elapsedSec,
      lat: lat,
      lon: lon,
      speedMs: speedMs,
      bearingDeg: bearingDeg,
      altitudeM: altitudeM,
      accuracyM: accuracyM,
      speedAccuracyMs: speedAccuracyMs,
      userAx: accel.userAx,
      userAy: accel.userAy,
      userAz: accel.userAz,
      accelMagRms: accel.accelMagRms,
      gpsProviderStatus: gpsStatus,
    );

    try {
      await _buffer.add(point);
    } catch (error) {
      // Buffer preserves unsaved points and retries on the next tick.
      debugPrint('[EVSense SQLite] Batch insert error (will retry): $error');
    }

    final idleJustTriggered = _idleDetector.recordSample(
      speedMs: speedMs,
      hasGpsFix: hasFreshFix,
      deltaSec: 1,
    );

    final totalPoints = _savedPointCount + _buffer.pendingCount;
    final elapsedMinutes = elapsedSec ~/ 60;

    if (idleJustTriggered) {
      await FlutterForegroundTask.updateService(
        notificationTitle: 'Arrived? Tap to finish trip',
        notificationText:
            'Vehicle idle > 10 min • ${_gpsDistanceKm.toStringAsFixed(1)} km • $elapsedMinutes min',
      );
    } else if (_tickCounter % _batchFlushSeconds == 0) {
      if (_idleDetector.isIdleAlertActive) {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Arrived? Tap to finish trip',
          notificationText:
              'Vehicle still idle • ${_gpsDistanceKm.toStringAsFixed(1)} km • $elapsedMinutes min',
        );
      } else {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'EVSense Recording Trip',
          notificationText:
              '${_gpsDistanceKm.toStringAsFixed(1)} km • $elapsedMinutes min • $totalPoints pts',
        );
      }
      debugPrint(
        '[EVSense Tick] t=${elapsedSec}s status=$gpsStatus '
        'acc=${accuracyM?.toStringAsFixed(1) ?? '-'}m '
        'speed=${speedMs != null ? (speedMs * 3.6).toStringAsFixed(1) : '-'}km/h '
        'dist=${_gpsDistanceKm.toStringAsFixed(3)}km '
        'saved=$_savedPointCount pending=${_buffer.pendingCount}',
      );
    }

    FlutterForegroundTask.sendDataToMain(<String, Object?>{
      'type': idleJustTriggered ? 'idle_alert' : 'telemetry_tick',
      'trip_id': tripId,
      'elapsed_sec': elapsedSec,
      'gps_distance_km': _gpsDistanceKm,
      'saved_point_count': _savedPointCount,
      'pending_point_count': _buffer.pendingCount,
      'total_point_count': totalPoints,
      'gps_provider_status': gpsStatus,
      'accuracy_m': accuracyM,
      'speed_ms': speedMs,
      'accel_mag_rms': accel.accelMagRms,
      'is_gyro_available': accel.isGyroAvailable,
      'is_idle_alert_active': _idleDetector.isIdleAlertActive,
      'consecutive_idle_sec': _idleDetector.consecutiveIdleSec,
      'last_flush_utc_ms': _lastFlushUtcMs,
    });
  }

  Future<void> _flushBatchToSqlite(List<TelemetryPoint> batch) async {
    final tripId = _tripId;
    if (tripId == null || batch.isEmpty) return;

    await _telemetryRepo.insertBatch(batch);
    _savedPointCount += batch.length;
    _lastFlushUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _tripRepo.updateRecordingProgress(
      tripId: tripId,
      pointCount: _savedPointCount,
      gpsDistanceKm: _gpsDistanceKm,
      durationSec: _lastElapsedSec,
    );
  }

  @override
  void onReceiveData(Object data) {
    if (data is Map && data['action'] == 'flush_now') {
      unawaited(
        _safeFlush().whenComplete(() {
          FlutterForegroundTask.sendDataToMain(<String, Object?>{
            'type': 'flushed',
          });
        }),
      );
    }
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp('/recording');
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    debugPrint('[EVSense Telemetry] onDestroy() flushing remaining buffer');
    _isStopping = true;
    _gpsFallbackTimer?.cancel();
    _gpsFallbackTimer = null;
    await _gpsSubscription?.cancel();
    await _accelSubscription?.cancel();
    _gpsSubscription = null;
    _accelSubscription = null;

    await _safeFlush();
  }

  Future<void> _safeFlush() async {
    try {
      await _buffer.flushNow();
    } catch (error) {
      debugPrint('[EVSense SQLite] Final flush error: $error');
    }
  }
}
