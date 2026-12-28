import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:evsense/core/sensors/telemetry_task_handler.dart';

/// Configures and controls the Android Foreground Service used for 1 Hz
/// offline telemetry recording.
abstract final class TelemetryForegroundService {
  static const int serviceId = 2026;

  /// Must be called once at app startup (before starting the service).
  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'evsense_telemetry_channel',
        channelName: 'EVSense Trip Recording',
        channelDescription:
            'Background GPS and driving telemetry recording status',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
        visibility: NotificationVisibility.VISIBILITY_PUBLIC,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(1000),
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: false,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
  }

  static Future<bool> get isRunning => FlutterForegroundTask.isRunningService;

  static Future<ServiceRequestResult> startForTrip({
    required String tripId,
    required int startEpochMs,
    int initialPointCount = 0,
    double initialGpsDistanceKm = 0.0,
    double? initialLastLat,
    double? initialLastLon,
  }) async {
    await FlutterForegroundTask.saveData(
      key: TelemetryServiceKeys.tripId,
      value: tripId,
    );
    await FlutterForegroundTask.saveData(
      key: TelemetryServiceKeys.startEpochMs,
      value: startEpochMs,
    );
    await FlutterForegroundTask.saveData(
      key: TelemetryServiceKeys.initialPointCount,
      value: initialPointCount,
    );
    await FlutterForegroundTask.saveData(
      key: TelemetryServiceKeys.initialGpsDistanceKm,
      value: initialGpsDistanceKm,
    );

    if (initialLastLat != null && initialLastLon != null) {
      await FlutterForegroundTask.saveData(
        key: TelemetryServiceKeys.initialLastLat,
        value: initialLastLat,
      );
      await FlutterForegroundTask.saveData(
        key: TelemetryServiceKeys.initialLastLon,
        value: initialLastLon,
      );
    } else {
      await FlutterForegroundTask.removeData(
        key: TelemetryServiceKeys.initialLastLat,
      );
      await FlutterForegroundTask.removeData(
        key: TelemetryServiceKeys.initialLastLon,
      );
    }

    if (await FlutterForegroundTask.isRunningService) {
      return FlutterForegroundTask.restartService();
    }

    return FlutterForegroundTask.startService(
      serviceId: serviceId,
      notificationTitle: 'EVSense Recording Trip',
      notificationText:
          '${initialGpsDistanceKm.toStringAsFixed(1)} km • $initialPointCount pts',
      notificationInitialRoute: '/recording',
      callback: startTelemetryCallback,
    );
  }

  static Future<ServiceRequestResult> stop() async {
    if (await FlutterForegroundTask.isRunningService) {
      final flushAck = Completer<void>();
      void onAck(Object data) {
        if (data is Map && data['type'] == 'flushed' && !flushAck.isCompleted) {
          flushAck.complete();
        }
      }

      FlutterForegroundTask.addTaskDataCallback(onAck);
      try {
        FlutterForegroundTask.sendDataToTask({'action': 'flush_now'});
        await flushAck.future.timeout(
          const Duration(milliseconds: 500),
          onTimeout: () {},
        );
      } finally {
        FlutterForegroundTask.removeTaskDataCallback(onAck);
      }

      final result = await FlutterForegroundTask.stopService();
      await clearStoredContext();
      return result;
    }
    await clearStoredContext();
    return const ServiceRequestSuccess();
  }

  static Future<void> clearStoredContext() async {
    await FlutterForegroundTask.removeData(key: TelemetryServiceKeys.tripId);
    await FlutterForegroundTask.removeData(
      key: TelemetryServiceKeys.startEpochMs,
    );
    await FlutterForegroundTask.removeData(
      key: TelemetryServiceKeys.initialPointCount,
    );
    await FlutterForegroundTask.removeData(
      key: TelemetryServiceKeys.initialGpsDistanceKm,
    );
    await FlutterForegroundTask.removeData(
      key: TelemetryServiceKeys.initialLastLat,
    );
    await FlutterForegroundTask.removeData(
      key: TelemetryServiceKeys.initialLastLon,
    );
  }
}
