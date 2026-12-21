/// Detects prolonged vehicle stop to prevent forgetting to stop trip recording.
///
/// Spec (Section 3.2 Module 4):
/// If GPS speed remains below `1.0 km/h` continuously for `10 minutes` (600 s),
/// fire an Idle Alert asking the driver whether they have arrived.
class IdleDetector {
  IdleDetector({
    this.speedThresholdKmh = 1.0,
    this.idleDurationSec = 600,
  });

  final double speedThresholdKmh;
  final int idleDurationSec;

  int _consecutiveIdleSec = 0;
  bool _alertTriggered = false;

  int get consecutiveIdleSec => _consecutiveIdleSec;
  bool get isIdleAlertActive => _alertTriggered;

  double get speedThresholdMs => speedThresholdKmh / 3.6;

  /// Advances the detector by [deltaSec] (typically 1 second).
  ///
  /// Returns `true` on the exact tick when the alert first transitions from
  /// inactive to active.
  bool recordSample({
    required double? speedMs,
    required bool hasGpsFix,
    int deltaSec = 1,
  }) {
    if (!hasGpsFix || speedMs == null) {
      // Do not falsely trigger idle alert during underground/tunnel NO_FIX.
      return false;
    }

    if (speedMs < speedThresholdMs) {
      _consecutiveIdleSec += deltaSec;
      if (!_alertTriggered && _consecutiveIdleSec >= idleDurationSec) {
        _alertTriggered = true;
        return true;
      }
    } else {
      _consecutiveIdleSec = 0;
      _alertTriggered = false;
    }
    return false;
  }

  void reset() {
    _consecutiveIdleSec = 0;
    _alertTriggered = false;
  }
}
