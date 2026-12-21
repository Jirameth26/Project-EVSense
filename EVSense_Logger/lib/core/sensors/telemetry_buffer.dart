import 'package:evsense/core/database/models/telemetry_point.dart';

typedef TelemetryBatchWriter = Future<void> Function(List<TelemetryPoint> batch);

/// Buffers 1 Hz [TelemetryPoint] items in memory and flushes them in batches
/// every [batchSize] points (default 5 seconds = 5 points) per Hard Rule 4.
///
/// If a flush throws, the batch is restored to the front of the buffer so no
/// telemetry points are dropped.
class TelemetryBuffer {
  TelemetryBuffer({
    required this.onFlush,
    this.batchSize = 5,
  });

  final TelemetryBatchWriter onFlush;
  final int batchSize;

  final List<TelemetryPoint> _pending = <TelemetryPoint>[];
  bool _isFlushing = false;
  int _flushedCount = 0;

  int get pendingCount => _pending.length;
  int get flushedCount => _flushedCount;
  bool get isFlushing => _isFlushing;

  /// Appends a point and triggers an async flush once [batchSize] is reached.
  Future<bool> add(TelemetryPoint point) async {
    _pending.add(point);
    if (_pending.length >= batchSize) {
      return flushNow();
    }
    return false;
  }

  /// Flushes all currently buffered points immediately (used on 5s threshold
  /// and on service stop/destroy).
  Future<bool> flushNow() async {
    if (_isFlushing || _pending.isEmpty) return false;

    _isFlushing = true;
    final batch = List<TelemetryPoint>.from(_pending);
    _pending.clear();

    try {
      await onFlush(batch);
      _flushedCount += batch.length;
      return true;
    } catch (_) {
      // Restore unsaved points at the front in original chronological order.
      _pending.insertAll(0, batch);
      rethrow;
    } finally {
      _isFlushing = false;
    }
  }
}
