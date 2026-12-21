import 'dart:math' as math;

/// Aggregated 1-second window of `UserAccelerometer` readings.
///
/// All fields are `null` when the device lacks a gyroscope (or no event has
/// arrived within the 3-second gyro-safe fallback window).
class AccelWindowSnapshot {
  const AccelWindowSnapshot({
    this.userAx,
    this.userAy,
    this.userAz,
    this.accelMagRms,
    required this.isGyroAvailable,
  });

  static const AccelWindowSnapshot unavailable = AccelWindowSnapshot(
    isGyroAvailable: false,
  );

  final double? userAx;
  final double? userAy;
  final double? userAz;
  final double? accelMagRms;
  final bool isGyroAvailable;
}

/// Accumulates `UserAccelerometer` samples over each 1-second tick with
/// Gyro-Safe Fallback (Hard Rule 7).
///
/// - If no event arrives within [fallbackTimeoutMs] (default 3000 ms) from
///   start, [isGyroAvailable] flips to `false` and snapshots return `NULL`
///   without blocking GPS recording.
/// - If a sample later arrives, [isGyroAvailable] automatically recovers.
class AccelWindowAccumulator {
  AccelWindowAccumulator({
    required this.startedAtMs,
    this.fallbackTimeoutMs = 3000,
  });

  final int fallbackTimeoutMs;
  final int startedAtMs;

  bool _hasReceivedAnyEvent = false;
  bool _streamErrored = false;

  int _sampleCount = 0;
  double _sumX = 0.0;
  double _sumY = 0.0;
  double _sumZ = 0.0;
  double _sumMagSq = 0.0;

  bool get hasReceivedAnyEvent => _hasReceivedAnyEvent;
  bool get streamErrored => _streamErrored;

  void addSample(double x, double y, double z) {
    _hasReceivedAnyEvent = true;
    _streamErrored = false;
    _sampleCount++;
    _sumX += x;
    _sumY += y;
    _sumZ += z;
    _sumMagSq += (x * x) + (y * y) + (z * z);
  }

  void markStreamError() {
    _streamErrored = true;
  }

  bool isGyroAvailableAt(int nowMs) {
    if (_streamErrored) return false;
    if (_hasReceivedAnyEvent) return true;
    return (nowMs - startedAtMs) < fallbackTimeoutMs;
  }

  /// Drains the current 1-second window and returns mean axes + RMS magnitude.
  AccelWindowSnapshot takeWindowSnapshot(int nowMs) {
    final available = isGyroAvailableAt(nowMs);
    if (!available || _sampleCount == 0) {
      _resetWindow();
      return AccelWindowSnapshot(isGyroAvailable: available);
    }

    final count = _sampleCount;
    final snapshot = AccelWindowSnapshot(
      userAx: _sumX / count,
      userAy: _sumY / count,
      userAz: _sumZ / count,
      accelMagRms: math.sqrt(_sumMagSq / count),
      isGyroAvailable: true,
    );
    _resetWindow();
    return snapshot;
  }

  void _resetWindow() {
    _sampleCount = 0;
    _sumX = 0.0;
    _sumY = 0.0;
    _sumZ = 0.0;
    _sumMagSq = 0.0;
  }
}
