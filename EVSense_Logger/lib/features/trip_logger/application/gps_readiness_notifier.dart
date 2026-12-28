import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:evsense/core/sensors/gps_stall_watchdog.dart';
import 'package:evsense/core/utils/geo_utils.dart';

enum GpsReadinessStatus {
  checking,
  ready,
  lowAccuracy,
  noFix,
  permissionRequired,
  serviceDisabled,
}

class GpsReadinessState {
  const GpsReadinessState({
    this.status = GpsReadinessStatus.checking,
    this.accuracyM,
  });

  final GpsReadinessStatus status;
  final double? accuracyM;

  GpsReadinessState copyWith({
    GpsReadinessStatus? status,
    double? accuracyM,
    bool clearAccuracy = false,
  }) {
    return GpsReadinessState(
      status: status ?? this.status,
      accuracyM: clearAccuracy ? null : (accuracyM ?? this.accuracyM),
    );
  }
}

final gpsReadinessProvider =
    NotifierProvider<GpsReadinessNotifier, GpsReadinessState>(
  GpsReadinessNotifier.new,
);

/// Live GPS readiness probe for the Pre-Trip screen.
///
/// Automatically stops listening before Foreground Service recording starts so
/// it never conflicts with `TelemetryForegroundService`.
class GpsReadinessNotifier extends Notifier<GpsReadinessState> {
  StreamSubscription<Position>? _subscription;

  @override
  GpsReadinessState build() {
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
    });
    return const GpsReadinessState();
  }

  Future<void> startMonitoring() async {
    await stopMonitoring();
    state = const GpsReadinessState(status: GpsReadinessStatus.checking);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        state = const GpsReadinessState(
          status: GpsReadinessStatus.serviceDisabled,
        );
        return;
      }

      final permission = await Geolocator.checkPermission();
      final allowed = permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
      if (!allowed) {
        state = const GpsReadinessState(
          status: GpsReadinessStatus.permissionRequired,
        );
        return;
      }

      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        final acceptable = GpsStallWatchdog.isAcceptableSeedPosition(
          positionTimestamp: lastKnown.timestamp,
          nowUtcMs: nowMs,
          accuracyM: lastKnown.accuracy,
        );
        if (acceptable) {
          _applyPosition(lastKnown);
        }
      }

      _subscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 0,
        ),
      ).listen(
        _applyPosition,
        onError: (_) {
          state = const GpsReadinessState(
            status: GpsReadinessStatus.noFix,
          );
        },
      );
    } catch (_) {
      state = const GpsReadinessState(status: GpsReadinessStatus.noFix);
    }
  }

  Future<void> stopMonitoring() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  void _applyPosition(Position position) {
    final accuracy = position.accuracy;
    final gpsStatus = GeoUtils.classifyGpsStatus(
      hasFix: true,
      accuracyM: accuracy,
    );
    if (gpsStatus == GpsProviderStatus.ok) {
      state = GpsReadinessState(
        status: GpsReadinessStatus.ready,
        accuracyM: accuracy,
      );
    } else if (gpsStatus == GpsProviderStatus.lowAccuracy) {
      state = GpsReadinessState(
        status: GpsReadinessStatus.lowAccuracy,
        accuracyM: accuracy,
      );
    } else {
      state = const GpsReadinessState(status: GpsReadinessStatus.noFix);
    }
  }
}
