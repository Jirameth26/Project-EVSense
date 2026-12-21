import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/app.dart';
import 'package:evsense/core/sensors/telemetry_foreground_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  TelemetryForegroundService.init();
  runApp(const ProviderScope(child: EvSenseApp()));
}
