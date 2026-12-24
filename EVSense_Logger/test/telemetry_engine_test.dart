import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:evsense/core/database/models/telemetry_point.dart';
import 'package:evsense/core/sensors/accel_window_accumulator.dart';
import 'package:evsense/core/sensors/gps_stall_watchdog.dart';
import 'package:evsense/core/sensors/idle_detector.dart';
import 'package:evsense/core/sensors/telemetry_buffer.dart';
import 'package:evsense/core/utils/geo_utils.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';

void main() {
  group('GeoUtils', () {
    test('classifies GPS status per Hard Rule 5 without dropping points', () {
      expect(
        GeoUtils.classifyGpsStatus(hasFix: false, accuracyM: 5.0),
        GpsProviderStatus.noFix,
      );
      expect(
        GeoUtils.classifyGpsStatus(hasFix: true, accuracyM: 12.4),
        GpsProviderStatus.ok,
      );
      expect(
        GeoUtils.classifyGpsStatus(hasFix: true, accuracyM: 20.0),
        GpsProviderStatus.ok,
      );
      expect(
        GeoUtils.classifyGpsStatus(hasFix: true, accuracyM: 20.1),
        GpsProviderStatus.lowAccuracy,
      );
      expect(
        GeoUtils.classifyGpsStatus(hasFix: true, accuracyM: null),
        GpsProviderStatus.lowAccuracy,
      );
    });

    test('computes Haversine distance accurately', () {
      // ~111.19 km per degree of latitude
      final meters = GeoUtils.haversineDistanceMeters(
        lat1: 14.0,
        lon1: 100.7,
        lat2: 14.001,
        lon2: 100.7,
      );
      expect(meters, closeTo(111.19, 1.0));
    });

    test('guards live GPS distance against jitter and teleport spikes', () {
      expect(
        GeoUtils.shouldAccumulateDistance(accuracyM: 10, deltaMeters: 0.5),
        isFalse,
      );
      expect(
        GeoUtils.shouldAccumulateDistance(accuracyM: 80, deltaMeters: 15.0),
        isFalse,
      );
      expect(
        GeoUtils.shouldAccumulateDistance(accuracyM: 10, deltaMeters: 200.0),
        isFalse,
      );
      expect(
        GeoUtils.shouldAccumulateDistance(accuracyM: 12, deltaMeters: 25.0),
        isTrue,
      );
      // Moving slowly in traffic (speedMs >= 0.5) allows 0.5m+ steps
      expect(
        GeoUtils.shouldAccumulateDistance(
          accuracyM: 10,
          deltaMeters: 0.7,
          speedMs: 0.7,
        ),
        isTrue,
      );
    });

    test('computeTotalDistanceKm preserves slow crawl, handles duplicate cached fixes, and rejects stationary drift/teleports', () {
      // 1. Stationary jitter around a single spot -> 0 km drift
      final stationaryPoints = <TelemetryPoint>[
        for (var i = 0; i < 10; i++)
          TelemetryPoint(
            tripId: 't_stat',
            timestampUtcMs: 1000000 + i * 1000,
            elapsedSec: i,
            lat: 14.0478400 + (i.isEven ? 0.000002 : -0.000002), // ~0.22m jitter
            lon: 100.8656600,
            speedMs: 0.0,
            accuracyM: 8.0,
          ),
      ];
      expect(GeoUtils.computeTotalDistanceKm(stationaryPoints), closeTo(0.0, 1e-6));

      // 2. Slow traffic crawl: 100 steps of ~0.7m each (~70m total) even with speedMs = null
      final crawlPoints = <TelemetryPoint>[
        for (var i = 0; i <= 100; i++)
          TelemetryPoint(
            tripId: 't_crawl',
            timestampUtcMs: 1000000 + i * 1000,
            elapsedSec: i,
            lat: 14.000000 + i * 0.0000063, // ~0.7m per second
            lon: 100.700000,
            speedMs: null,
            accuracyM: 8.0,
          ),
      ];
      expect(
        GeoUtils.computeTotalDistanceKm(crawlPoints),
        closeTo(0.070, 0.005),
      );

      // 3. Duplicate cached coordinates followed by 4-second highway jump (100m in 4s = 25 m/s)
      final highwayWithDuplicates = <TelemetryPoint>[
        const TelemetryPoint(
          tripId: 't_hw',
          timestampUtcMs: 1000000,
          elapsedSec: 0,
          lat: 14.0000,
          lon: 100.7000,
          speedMs: 25.0,
          accuracyM: 10.0,
        ),
        // Cached duplicate at t=1s, 2s, 3s
        const TelemetryPoint(
          tripId: 't_hw',
          timestampUtcMs: 1001000,
          elapsedSec: 1,
          lat: 14.0000,
          lon: 100.7000,
          speedMs: 25.0,
          accuracyM: 10.0,
        ),
        const TelemetryPoint(
          tripId: 't_hw',
          timestampUtcMs: 1003000,
          elapsedSec: 3,
          lat: 14.0000,
          lon: 100.7000,
          speedMs: 25.0,
          accuracyM: 10.0,
        ),
        // Real fix at t=4s: ~111m north (valid for 4s, would fail if dt was reset to 1s!)
        const TelemetryPoint(
          tripId: 't_hw',
          timestampUtcMs: 1004000,
          elapsedSec: 4,
          lat: 14.0010,
          lon: 100.7000,
          speedMs: 27.0,
          accuracyM: 10.0,
        ),
      ];
      expect(
        GeoUtils.computeTotalDistanceKm(highwayWithDuplicates),
        closeTo(0.1112, 0.002),
      );

      // 4. Teleport spike (1.1 km in 1s) is rejected without adding bogus distance
      final withTeleport = <TelemetryPoint>[
        const TelemetryPoint(
          tripId: 't_tp',
          timestampUtcMs: 1000000,
          elapsedSec: 0,
          lat: 14.0000,
          lon: 100.7000,
          speedMs: 15.0,
          accuracyM: 10.0,
        ),
        const TelemetryPoint(
          tripId: 't_tp',
          timestampUtcMs: 1001000,
          elapsedSec: 1,
          lat: 14.0100, // ~1.11 km jump in 1s -> teleport
          lon: 100.7000,
          speedMs: 15.0,
          accuracyM: 10.0,
        ),
      ];
      expect(GeoUtils.computeTotalDistanceKm(withTeleport), closeTo(0.0, 1e-6));
    });
  });

  group('AccelWindowAccumulator (Gyro-Safe Fallback)', () {
    test('averages axes and computes RMS magnitude over 1-second window', () {
      final acc = AccelWindowAccumulator(startedAtMs: 1000);
      acc.addSample(3.0, 4.0, 0.0); // mag = 5.0, mag^2 = 25
      acc.addSample(0.0, 0.0, 0.0); // mag = 0.0, mag^2 = 0

      final snap = acc.takeWindowSnapshot(2000);
      expect(snap.isGyroAvailable, isTrue);
      expect(snap.userAx, closeTo(1.5, 1e-6));
      expect(snap.userAy, closeTo(2.0, 1e-6));
      expect(snap.userAz, closeTo(0.0, 1e-6));
      expect(snap.accelMagRms, closeTo(math.sqrt(12.5), 1e-6));

      // Window resets after draining
      final next = acc.takeWindowSnapshot(3000);
      expect(next.isGyroAvailable, isTrue);
      expect(next.accelMagRms, isNull);
    });

    test('falls back to NULL when no event arrives within 3 seconds', () {
      final acc = AccelWindowAccumulator(
        startedAtMs: 1000,
        fallbackTimeoutMs: 3000,
      );

      final beforeTimeout = acc.takeWindowSnapshot(3500);
      expect(beforeTimeout.isGyroAvailable, isTrue);
      expect(beforeTimeout.accelMagRms, isNull);

      final afterTimeout = acc.takeWindowSnapshot(4000);
      expect(afterTimeout.isGyroAvailable, isFalse);
      expect(afterTimeout.userAx, isNull);
      expect(afterTimeout.userAy, isNull);
      expect(afterTimeout.userAz, isNull);
      expect(afterTimeout.accelMagRms, isNull);
    });

    test('marks gyro unavailable immediately on stream error', () {
      final acc = AccelWindowAccumulator(startedAtMs: 1000);
      acc.markStreamError();

      final snap = acc.takeWindowSnapshot(1500);
      expect(snap.isGyroAvailable, isFalse);
      expect(snap.accelMagRms, isNull);
    });
  });

  group('IdleDetector', () {
    test('fires once after 10 minutes below 1.0 km/h and resets on movement', () {
      final detector = IdleDetector(
        speedThresholdKmh: 1.0,
        idleDurationSec: 600,
      );

      for (var i = 0; i < 599; i++) {
        final fired = detector.recordSample(speedMs: 0.1, hasGpsFix: true);
        expect(fired, isFalse);
      }

      // 600th second triggers alert
      expect(detector.recordSample(speedMs: 0.1, hasGpsFix: true), isTrue);
      expect(detector.isIdleAlertActive, isTrue);

      // Subsequent idle seconds do not re-fire
      expect(detector.recordSample(speedMs: 0.0, hasGpsFix: true), isFalse);
      expect(detector.isIdleAlertActive, isTrue);

      // Moving >= 1.0 km/h resets state
      expect(detector.recordSample(speedMs: 2.0, hasGpsFix: true), isFalse);
      expect(detector.isIdleAlertActive, isFalse);
      expect(detector.consecutiveIdleSec, 0);
    });

    test('does not increment idle timer when GPS has NO_FIX', () {
      final detector = IdleDetector(idleDurationSec: 5);
      for (var i = 0; i < 10; i++) {
        expect(detector.recordSample(speedMs: 0.0, hasGpsFix: false), isFalse);
      }
      expect(detector.isIdleAlertActive, isFalse);
      expect(detector.consecutiveIdleSec, 0);
    });
  });

  group('TelemetryBuffer', () {
    TelemetryPoint makePoint(int sec) => TelemetryPoint(
          tripId: 'trip-1',
          timestampUtcMs: 1700000000000 + (sec * 1000),
          elapsedSec: sec,
          gpsProviderStatus: GpsProviderStatus.ok,
        );

    test('flushes automatically every 5 points and flushes remainder on stop', () async {
      final flushedBatches = <int>[];
      final buffer = TelemetryBuffer(
        batchSize: 5,
        onFlush: (batch) async {
          flushedBatches.add(batch.length);
        },
      );

      for (var i = 0; i < 4; i++) {
        expect(await buffer.add(makePoint(i)), isFalse);
      }
      expect(buffer.pendingCount, 4);
      expect(flushedBatches, isEmpty);

      // 5th point triggers batch flush
      expect(await buffer.add(makePoint(4)), isTrue);
      expect(buffer.pendingCount, 0);
      expect(buffer.flushedCount, 5);
      expect(flushedBatches, [5]);

      // Add 2 more points and flushNow on destroy
      await buffer.add(makePoint(5));
      await buffer.add(makePoint(6));
      expect(await buffer.flushNow(), isTrue);
      expect(buffer.flushedCount, 7);
      expect(flushedBatches, [5, 2]);
    });

    test('preserves points in order when flush throws', () async {
      var shouldFail = true;
      final savedOrder = <int>[];
      final buffer = TelemetryBuffer(
        batchSize: 2,
        onFlush: (batch) async {
          if (shouldFail) {
            throw StateError('transient sqlite error');
          }
          savedOrder.addAll(batch.map((p) => p.elapsedSec));
        },
      );

      await buffer.add(makePoint(0));
      await expectLater(buffer.add(makePoint(1)), throwsStateError);
      expect(buffer.pendingCount, 2);

      shouldFail = false;
      expect(await buffer.add(makePoint(2)), isTrue);
      expect(savedOrder, [0, 1, 2]);
    });
  });

  group('TripRecorderState.applyTaskData', () {
    test('updates gpsProviderStatus, speedMs, accuracyM, and gpsDistanceKm for HUD', () {
      const initial = TripRecorderState(phase: TripRecorderPhase.recording);

      final updated = initial.applyTaskData(<String, Object?>{
        'type': 'telemetry_tick',
        'trip_id': 'trip-1',
        'elapsed_sec': 12,
        'gps_distance_km': 0.42,
        'saved_point_count': 10,
        'pending_point_count': 2,
        'gps_provider_status': GpsProviderStatus.ok,
        'accuracy_m': 4.5,
        'speed_ms': 10.0,
        'accel_mag_rms': 0.35,
        'is_gyro_available': true,
        'is_idle_alert_active': false,
        'consecutive_idle_sec': 0,
        'last_flush_utc_ms': 1700000010000,
      });

      expect(updated.gpsProviderStatus, GpsProviderStatus.ok);
      expect(updated.accuracyM, 4.5);
      expect(updated.speedMs, 10.0);
      expect(updated.speedKmh, closeTo(36.0, 1e-6));
      expect(updated.gpsDistanceKm, closeTo(0.42, 1e-6));
      expect(updated.savedPointCount, 10);
      expect(updated.pendingPointCount, 2);

      // Transitions back to NO_FIX and clears speed/accuracy cleanly
      final lostFix = updated.applyTaskData(<String, Object?>{
        'type': 'telemetry_tick',
        'trip_id': 'trip-1',
        'elapsed_sec': 18,
        'gps_distance_km': 0.42,
        'saved_point_count': 15,
        'pending_point_count': 3,
        'gps_provider_status': GpsProviderStatus.noFix,
        'accuracy_m': null,
        'speed_ms': null,
        'accel_mag_rms': null,
        'is_gyro_available': false,
        'is_idle_alert_active': false,
        'consecutive_idle_sec': 0,
        'last_flush_utc_ms': 1700000015000,
      });

      expect(lostFix.gpsProviderStatus, GpsProviderStatus.noFix);
      expect(lostFix.accuracyM, isNull);
      expect(lostFix.speedMs, isNull);
      expect(lostFix.speedKmh, isNull);
      expect(lostFix.isGyroAvailable, isFalse);
    });
  });

  group('GpsStallWatchdog', () {
    test('escalates from poll (10s) to LocationManager restart (15s, 45s) and resets on fix', () {
      final watchdog = GpsStallWatchdog();

      // Fresh fixes keep counter at 0 and return none
      for (var i = 0; i < 5; i++) {
        expect(watchdog.onTick(hasFreshFix: true), GpsWatchdogAction.none);
        expect(watchdog.consecutiveStaleTicks, 0);
      }

      // 1..9s stale -> none
      for (var s = 1; s <= 9; s++) {
        expect(watchdog.onTick(hasFreshFix: false), GpsWatchdogAction.none);
      }

      // 10s stale -> pollCurrentPosition
      expect(
        watchdog.onTick(hasFreshFix: false),
        GpsWatchdogAction.pollCurrentPosition,
      );

      // 11..14s stale -> none
      for (var s = 11; s <= 14; s++) {
        expect(watchdog.onTick(hasFreshFix: false), GpsWatchdogAction.none);
      }

      // 15s stale -> restartWithLocationManager
      expect(
        watchdog.onTick(hasFreshFix: false),
        GpsWatchdogAction.restartWithLocationManager,
      );

      // 16..19s -> none, 20s -> poll
      for (var s = 16; s <= 19; s++) {
        expect(watchdog.onTick(hasFreshFix: false), GpsWatchdogAction.none);
      }
      expect(
        watchdog.onTick(hasFreshFix: false),
        GpsWatchdogAction.pollCurrentPosition,
      );

      // Advance to 45s -> second restartWithLocationManager
      GpsWatchdogAction? actionAt45;
      for (var s = 21; s <= 45; s++) {
        final action = watchdog.onTick(hasFreshFix: false);
        if (s == 45) actionAt45 = action;
      }
      expect(actionAt45, GpsWatchdogAction.restartWithLocationManager);

      // Fresh fix resets stall counter immediately
      watchdog.recordFreshFix();
      expect(watchdog.consecutiveStaleTicks, 0);
      expect(watchdog.onTick(hasFreshFix: true), GpsWatchdogAction.none);
    });

    test('isAcceptableSeedPosition rejects stale or low-accuracy cached cell-tower fixes', () {
      final now = DateTime.utc(2026, 12, 24, 11, 43, 49);
      final nowMs = now.millisecondsSinceEpoch;

      // Fresh, accurate GPS fix (5s old, 12m) -> accepted
      expect(
        GpsStallWatchdog.isAcceptableSeedPosition(
          positionTimestamp: now.subtract(const Duration(seconds: 5)),
          nowUtcMs: nowMs,
          accuracyM: 12.0,
        ),
        isTrue,
      );

      // Low-accuracy cached cell-tower fix (62.05m, exact d367f383 case) -> rejected
      expect(
        GpsStallWatchdog.isAcceptableSeedPosition(
          positionTimestamp: now.subtract(const Duration(seconds: 2)),
          nowUtcMs: nowMs,
          accuracyM: 62.05,
        ),
        isFalse,
      );

      // Stale fix (60s old, 8m) -> rejected
      expect(
        GpsStallWatchdog.isAcceptableSeedPosition(
          positionTimestamp: now.subtract(const Duration(seconds: 60)),
          nowUtcMs: nowMs,
          accuracyM: 8.0,
        ),
        isFalse,
      );

      // Missing timestamp or accuracy -> rejected
      expect(
        GpsStallWatchdog.isAcceptableSeedPosition(
          positionTimestamp: null,
          nowUtcMs: nowMs,
          accuracyM: 8.0,
        ),
        isFalse,
      );
      expect(
        GpsStallWatchdog.isAcceptableSeedPosition(
          positionTimestamp: now,
          nowUtcMs: nowMs,
          accuracyM: null,
        ),
        isFalse,
      );
    });
  });
}
