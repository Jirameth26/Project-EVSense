import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

enum OemBrand { realmeOppo, samsung, xiaomi, vivo }

class PermissionGuardState {
  const PermissionGuardState({
    this.isLoading = false,
    this.locationWhenInUseGranted = false,
    this.locationAlwaysGranted = false,
    this.notificationGranted = false,
    this.batteryOptimizationIgnored = false,
    this.cameraGranted = false,
    this.androidSdkInt,
    this.deviceManufacturer = '',
    this.detectedOem = OemBrand.realmeOppo,
    this.statusMessage,
  });

  final bool isLoading;
  final bool locationWhenInUseGranted;
  final bool locationAlwaysGranted;
  final bool notificationGranted;
  final bool batteryOptimizationIgnored;
  final bool cameraGranted;
  final int? androidSdkInt;
  final String deviceManufacturer;
  final OemBrand detectedOem;
  final String? statusMessage;

  /// True when Android 13+ (API 33+) runtime notification permission applies.
  bool get requiresRuntimeNotification =>
      androidSdkInt != null && androidSdkInt! >= 33;

  /// True when all required background-telemetry permissions are granted.
  /// Camera is intentionally excluded because dashboard photos are optional.
  bool get allRequiredReady =>
      locationWhenInUseGranted &&
      locationAlwaysGranted &&
      notificationGranted &&
      batteryOptimizationIgnored;

  /// Minimum guard needed to start recording without SecurityException.
  bool get canStartRecording => locationWhenInUseGranted;

  int get completedRequiredCount {
    var count = 0;
    if (locationWhenInUseGranted) count++;
    if (locationAlwaysGranted) count++;
    if (notificationGranted) count++;
    if (batteryOptimizationIgnored) count++;
    return count;
  }

  PermissionGuardState copyWith({
    bool? isLoading,
    bool? locationWhenInUseGranted,
    bool? locationAlwaysGranted,
    bool? notificationGranted,
    bool? batteryOptimizationIgnored,
    bool? cameraGranted,
    int? androidSdkInt,
    String? deviceManufacturer,
    OemBrand? detectedOem,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return PermissionGuardState(
      isLoading: isLoading ?? this.isLoading,
      locationWhenInUseGranted:
          locationWhenInUseGranted ?? this.locationWhenInUseGranted,
      locationAlwaysGranted:
          locationAlwaysGranted ?? this.locationAlwaysGranted,
      notificationGranted: notificationGranted ?? this.notificationGranted,
      batteryOptimizationIgnored:
          batteryOptimizationIgnored ?? this.batteryOptimizationIgnored,
      cameraGranted: cameraGranted ?? this.cameraGranted,
      androidSdkInt: androidSdkInt ?? this.androidSdkInt,
      deviceManufacturer: deviceManufacturer ?? this.deviceManufacturer,
      detectedOem: detectedOem ?? this.detectedOem,
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

final permissionGuardProvider =
    NotifierProvider<PermissionGuardNotifier, PermissionGuardState>(
  PermissionGuardNotifier.new,
);

class PermissionGuardNotifier extends Notifier<PermissionGuardState> {
  @override
  PermissionGuardState build() {
    return const PermissionGuardState();
  }

  Future<void> refreshStatus() async {
    state = state.copyWith(isLoading: true, clearStatusMessage: true);

    try {
      int? sdkInt;
      var manufacturer = '';
      var detectedOem = state.detectedOem;

      if (Platform.isAndroid) {
        try {
          final info = await DeviceInfoPlugin().androidInfo;
          sdkInt = info.version.sdkInt;
          manufacturer = info.manufacturer;
          detectedOem = _detectOemBrand('${info.manufacturer} ${info.brand}');
        } catch (_) {
          // Keep defaults if device info fails in test environments.
        }
      }

      final whenInUse = await Permission.locationWhenInUse.status;
      final always = await Permission.locationAlways.status;
      final camera = await Permission.camera.status;

      // On Android < 13 (API < 33, e.g., Android 11 RMX2103), notifications
      // are granted by default at install time.
      bool notifGranted = true;
      if (sdkInt == null || sdkInt >= 33) {
        final fgNotif =
            await FlutterForegroundTask.checkNotificationPermission();
        notifGranted = fgNotif == NotificationPermission.granted;
      }

      bool batteryIgnored = false;
      try {
        batteryIgnored =
            await FlutterForegroundTask.isIgnoringBatteryOptimizations;
      } catch (_) {
        batteryIgnored =
            (await Permission.ignoreBatteryOptimizations.status).isGranted;
      }

      state = state.copyWith(
        isLoading: false,
        locationWhenInUseGranted: whenInUse.isGranted || always.isGranted,
        locationAlwaysGranted: always.isGranted,
        notificationGranted: notifGranted,
        batteryOptimizationIgnored: batteryIgnored,
        cameraGranted: camera.isGranted,
        androidSdkInt: sdkInt,
        deviceManufacturer: manufacturer,
        detectedOem: detectedOem,
      );
    } catch (_) {
      state = state.copyWith(isLoading: false);
    }
  }

  /// Step 1 of 2-step Location permission: request Fine / While Using App first.
  Future<void> requestLocationWhenInUse() async {
    final result = await Permission.locationWhenInUse.request();
    if (result.isPermanentlyDenied) {
      state = state.copyWith(
        statusMessage:
            'สิทธิ์ตำแหน่งถูกปฏิเสธถาวร กรุณาเปิดในหน้าตั้งค่าแอป',
      );
      await openAppSettings();
    } else if (!result.isGranted) {
      state = state.copyWith(
        statusMessage: 'กรุณาอนุญาตสิทธิ์ตำแหน่ง (ขณะใช้แอป) ก่อนทำขั้นถัดไป',
      );
    }
    await refreshStatus();
  }

  /// Step 2 of 2-step Location permission: request Background / Always only
  /// after Step 1 is granted (prevents silent denial on Android 11+).
  Future<void> requestLocationAlways() async {
    if (!state.locationWhenInUseGranted) {
      state = state.copyWith(
        statusMessage: 'กรุณาอนุญาตขั้นที่ 1 (ขณะใช้แอป) ให้ผ่านก่อน',
      );
      return;
    }

    final result = await Permission.locationAlways.request();
    if (!result.isGranted) {
      state = state.copyWith(
        statusMessage:
            'บน Android 11+ กรุณาเลือก "อนุญาตตลอดเวลา (Allow all the time)" ในหน้าตั้งค่าสิทธิ์ตำแหน่ง',
      );
      if (result.isPermanentlyDenied) {
        await openAppSettings();
      }
    }
    await refreshStatus();
  }

  Future<void> requestNotification() async {
    if (!state.requiresRuntimeNotification && state.androidSdkInt != null) {
      state = state.copyWith(
        notificationGranted: true,
        statusMessage: 'Android รุ่นนี้เปิดสิทธิ์แจ้งเตือนให้อัตโนมัติแล้ว',
      );
      return;
    }

    final result = await FlutterForegroundTask.requestNotificationPermission();
    if (result != NotificationPermission.granted) {
      state = state.copyWith(
        statusMessage:
            'กรุณาเปิดสิทธิ์แจ้งเตือนเพื่อให้แสดงสถานะบันทึกทริปตลอดเวลา',
      );
    }
    await refreshStatus();
  }

  Future<void> requestBatteryOptimization() async {
    try {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    } catch (_) {
      await openAppSettings();
    }
    await refreshStatus();
  }

  Future<void> requestCamera() async {
    final result = await Permission.camera.request();
    if (result.isPermanentlyDenied) {
      state = state.copyWith(
        statusMessage:
            'สิทธิ์กล้องถูกปิดไว้ กรุณาเปิดในหน้าตั้งค่าแอป (หากต้องการถ่ายรูปหน้าปัด)',
      );
      await openAppSettings();
    }
    await refreshStatus();
  }

  Future<void> openSystemAppSettings() async {
    await openAppSettings();
  }

  static OemBrand _detectOemBrand(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('samsung')) return OemBrand.samsung;
    if (lower.contains('xiaomi') ||
        lower.contains('redmi') ||
        lower.contains('poco')) {
      return OemBrand.xiaomi;
    }
    if (lower.contains('vivo') || lower.contains('iqoo')) {
      return OemBrand.vivo;
    }
    return OemBrand.realmeOppo;
  }
}
