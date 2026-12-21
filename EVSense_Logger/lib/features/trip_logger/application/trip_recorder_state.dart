import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/utils/geo_utils.dart';

enum TripRecorderPhase {
  idle,
  crashRecovered,
  starting,
  recording,
  stopping,
}

class TripRecorderState {
  const TripRecorderState({
    this.phase = TripRecorderPhase.idle,
    this.activeTrip,
    this.recoveredTrip,
    this.elapsedSec = 0,
    this.gpsDistanceKm = 0.0,
    this.savedPointCount = 0,
    this.pendingPointCount = 0,
    this.gpsProviderStatus = GpsProviderStatus.noFix,
    this.accuracyM,
    this.speedMs,
    this.accelMagRms,
    this.isGyroAvailable = true,
    this.isIdleAlertActive = false,
    this.consecutiveIdleSec = 0,
    this.lastFlushUtcMs,
    this.errorMessage,
  });

  final TripRecorderPhase phase;
  final Trip? activeTrip;
  final Trip? recoveredTrip;

  final int elapsedSec;
  final double gpsDistanceKm;
  final int savedPointCount;
  final int pendingPointCount;

  final String gpsProviderStatus;
  final double? accuracyM;
  final double? speedMs;
  final double? accelMagRms;
  final bool isGyroAvailable;

  final bool isIdleAlertActive;
  final int consecutiveIdleSec;
  final int? lastFlushUtcMs;
  final String? errorMessage;

  int get totalPointCount => savedPointCount + pendingPointCount;
  bool get isRecording => phase == TripRecorderPhase.recording;
  bool get hasRecoveredTrip =>
      phase == TripRecorderPhase.crashRecovered && recoveredTrip != null;

  double? get speedKmh => speedMs == null ? null : speedMs! * 3.6;

  TripRecorderState copyWith({
    TripRecorderPhase? phase,
    Trip? activeTrip,
    bool clearActiveTrip = false,
    Trip? recoveredTrip,
    bool clearRecoveredTrip = false,
    int? elapsedSec,
    double? gpsDistanceKm,
    int? savedPointCount,
    int? pendingPointCount,
    String? gpsProviderStatus,
    double? accuracyM,
    bool clearAccuracyM = false,
    double? speedMs,
    bool clearSpeedMs = false,
    double? accelMagRms,
    bool clearAccelMagRms = false,
    bool? isGyroAvailable,
    bool? isIdleAlertActive,
    int? consecutiveIdleSec,
    int? lastFlushUtcMs,
    bool clearLastFlushUtcMs = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return TripRecorderState(
      phase: phase ?? this.phase,
      activeTrip: clearActiveTrip ? null : (activeTrip ?? this.activeTrip),
      recoveredTrip:
          clearRecoveredTrip ? null : (recoveredTrip ?? this.recoveredTrip),
      elapsedSec: elapsedSec ?? this.elapsedSec,
      gpsDistanceKm: gpsDistanceKm ?? this.gpsDistanceKm,
      savedPointCount: savedPointCount ?? this.savedPointCount,
      pendingPointCount: pendingPointCount ?? this.pendingPointCount,
      gpsProviderStatus: gpsProviderStatus ?? this.gpsProviderStatus,
      accuracyM: clearAccuracyM ? null : (accuracyM ?? this.accuracyM),
      speedMs: clearSpeedMs ? null : (speedMs ?? this.speedMs),
      accelMagRms: clearAccelMagRms ? null : (accelMagRms ?? this.accelMagRms),
      isGyroAvailable: isGyroAvailable ?? this.isGyroAvailable,
      isIdleAlertActive: isIdleAlertActive ?? this.isIdleAlertActive,
      consecutiveIdleSec: consecutiveIdleSec ?? this.consecutiveIdleSec,
      lastFlushUtcMs:
          clearLastFlushUtcMs ? null : (lastFlushUtcMs ?? this.lastFlushUtcMs),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  /// Applies a `telemetry_tick` or `idle_alert` map sent from
  /// `FlutterForegroundTask.sendDataToMain(...)`.
  TripRecorderState applyTaskData(Map<Object?, Object?> data) {
    final type = data['type'];
    if (type != 'telemetry_tick' && type != 'idle_alert') {
      return this;
    }

    final incomingTripId = data['trip_id'] as String?;
    if (activeTrip != null &&
        incomingTripId != null &&
        incomingTripId != activeTrip!.tripId) {
      return this;
    }

    final accuracy = (data['accuracy_m'] as num?)?.toDouble();
    final speed = (data['speed_ms'] as num?)?.toDouble();
    final rms = (data['accel_mag_rms'] as num?)?.toDouble();
    final lastFlush = (data['last_flush_utc_ms'] as num?)?.toInt();

    return copyWith(
      phase: TripRecorderPhase.recording,
      elapsedSec: (data['elapsed_sec'] as num?)?.toInt() ?? elapsedSec,
      gpsDistanceKm:
          (data['gps_distance_km'] as num?)?.toDouble() ?? gpsDistanceKm,
      savedPointCount:
          (data['saved_point_count'] as num?)?.toInt() ?? savedPointCount,
      pendingPointCount:
          (data['pending_point_count'] as num?)?.toInt() ?? pendingPointCount,
      gpsProviderStatus:
          (data['gps_provider_status'] as String?) ?? gpsProviderStatus,
      accuracyM: accuracy,
      clearAccuracyM: accuracy == null,
      speedMs: speed,
      clearSpeedMs: speed == null,
      accelMagRms: rms,
      clearAccelMagRms: rms == null,
      isGyroAvailable:
          (data['is_gyro_available'] as bool?) ?? isGyroAvailable,
      isIdleAlertActive:
          (data['is_idle_alert_active'] as bool?) ?? isIdleAlertActive,
      consecutiveIdleSec: (data['consecutive_idle_sec'] as num?)?.toInt() ??
          consecutiveIdleSec,
      lastFlushUtcMs: lastFlush,
      clearLastFlushUtcMs: lastFlush == null,
    );
  }
}
