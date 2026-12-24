/// Recovery action recommended by [GpsStallWatchdog] on a 1 Hz telemetry tick.
enum GpsWatchdogAction {
  /// GPS is healthy or still within the grace window; no recovery needed.
  none,

  /// Actively poll `Geolocator.getCurrentPosition()` to nudge the OS provider.
  pollCurrentPosition,

  /// Re-subscribe the position stream with `forceLocationManager: true`
  /// (Android native GPS provider) and trigger an immediate position poll.
  restartWithLocationManager,
}

/// Pure-Dart mid-trip GPS stall watchdog and seed-position filter.
///
/// Designed to recover from aggressive OEM background throttling (e.g. ColorOS
/// on OPPO Reno6 Z 5G pausing `FusedLocationProvider` mid-trip while the screen
/// is off) and to prevent stale cell-tower `getLastKnownPosition()` fixes from
/// polluting distance anchors after an OS service restart.
class GpsStallWatchdog {
  static const int defaultPollIntervalSec = 10;
  static const int defaultRestartThresholdSec = 15;
  static const int defaultRestartRepeatIntervalSec = 30;
  static const int defaultMaxSeedAgeMs = 30000;
  static const double defaultMaxSeedAccuracyMeters = 25.0;

  final int pollIntervalSec;
  final int restartThresholdSec;
  final int restartRepeatIntervalSec;

  int _consecutiveStaleTicks = 0;

  GpsStallWatchdog({
    this.pollIntervalSec = defaultPollIntervalSec,
    this.restartThresholdSec = defaultRestartThresholdSec,
    this.restartRepeatIntervalSec = defaultRestartRepeatIntervalSec,
  });

  int get consecutiveStaleTicks => _consecutiveStaleTicks;

  /// Resets the stall counter immediately when a fresh GPS fix arrives.
  void recordFreshFix() {
    _consecutiveStaleTicks = 0;
  }

  /// Evaluates a single 1 Hz tick and returns the recovery action to take.
  GpsWatchdogAction onTick({required bool hasFreshFix}) {
    if (hasFreshFix) {
      _consecutiveStaleTicks = 0;
      return GpsWatchdogAction.none;
    }

    _consecutiveStaleTicks++;

    if (_consecutiveStaleTicks == restartThresholdSec ||
        (_consecutiveStaleTicks > restartThresholdSec &&
            (_consecutiveStaleTicks - restartThresholdSec) %
                    restartRepeatIntervalSec ==
                0)) {
      return GpsWatchdogAction.restartWithLocationManager;
    }

    if (_consecutiveStaleTicks >= pollIntervalSec &&
        _consecutiveStaleTicks % pollIntervalSec == 0) {
      return GpsWatchdogAction.pollCurrentPosition;
    }

    return GpsWatchdogAction.none;
  }

  /// Returns true only if a cached `getLastKnownPosition()` fix is both recent
  /// and accurate enough to seed the live position without corrupting distance
  /// anchors after a service restart.
  static bool isAcceptableSeedPosition({
    required DateTime? positionTimestamp,
    required int nowUtcMs,
    required double? accuracyM,
    int maxAgeMs = defaultMaxSeedAgeMs,
    double maxAccuracyMeters = defaultMaxSeedAccuracyMeters,
  }) {
    if (positionTimestamp == null) return false;
    if (accuracyM == null ||
        !accuracyM.isFinite ||
        accuracyM < 0 ||
        accuracyM > maxAccuracyMeters) {
      return false;
    }

    final ageMs = nowUtcMs - positionTimestamp.toUtc().millisecondsSinceEpoch;
    if (ageMs < -5000 || ageMs > maxAgeMs) {
      return false;
    }
    return true;
  }
}
