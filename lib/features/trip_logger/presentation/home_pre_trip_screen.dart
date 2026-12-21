import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/models/vehicle.dart';
import 'package:evsense/core/router/app_router.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';

class _Phase0BootstrapData {
  const _Phase0BootstrapData({
    required this.diagnostics,
    required this.defaultVehicle,
    required this.defaultDriver,
  });

  final DatabaseDiagnostics diagnostics;
  final Vehicle? defaultVehicle;
  final Driver? defaultDriver;
}

final _phase0BootstrapProvider = FutureProvider<_Phase0BootstrapData>((
  ref,
) async {
  final dbHelper = ref.watch(databaseHelperProvider);
  final vehicleRepo = ref.watch(vehicleRepositoryProvider);
  final driverRepo = ref.watch(driverRepositoryProvider);

  final diagnostics = await dbHelper.readDiagnostics();
  final vehicle = await vehicleRepo.getById(DefaultSeedData.defaultVehicleId);
  final driver = await driverRepo.getById(DefaultSeedData.defaultDriverId);

  return _Phase0BootstrapData(
    diagnostics: diagnostics,
    defaultVehicle: vehicle,
    defaultDriver: driver,
  );
});

class HomePreTripScreen extends ConsumerStatefulWidget {
  const HomePreTripScreen({super.key});

  @override
  ConsumerState<HomePreTripScreen> createState() => _HomePreTripScreenState();
}

class _HomePreTripScreenState extends ConsumerState<HomePreTripScreen> {
  final _socController = TextEditingController(text: '80');
  final _odoController = TextEditingController(text: '1000');
  String? _permissionNotice;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(tripRecorderProvider.notifier).checkActiveOrCrashedTrip(),
    );
  }

  @override
  void dispose() {
    _socController.dispose();
    _odoController.dispose();
    super.dispose();
  }

  /// 2-step Location permission request (Android 11+ safe) + Notification.
  Future<void> _requestTelemetryPermissions() async {
    final fineStatus = await Permission.locationWhenInUse.request();
    if (!fineStatus.isGranted) {
      if (!mounted) return;
      setState(() {
        _permissionNotice = 'ยังไม่ได้รับสิทธิ์ตำแหน่ง (While Using App)';
      });
      return;
    }

    final bgStatus = await Permission.locationAlways.request();
    final notifStatus =
        await FlutterForegroundTask.requestNotificationPermission();

    if (!mounted) return;
    setState(() {
      _permissionNotice =
          'Fine: ผ่าน • Background: ${bgStatus.isGranted ? 'ผ่าน' : 'ยังไม่อนุญาต'} • '
          'Notification: ${notifStatus == NotificationPermission.granted ? 'ผ่าน' : 'ยังไม่อนุญาต'}';
    });
  }

  Future<void> _startTestTrip() async {
    final soc = double.tryParse(_socController.text.trim()) ?? 80.0;
    final odo = double.tryParse(_odoController.text.trim()) ?? 1000.0;

    final started = await ref.read(tripRecorderProvider.notifier).startTrip(
          startSoc: soc,
          startOdoKm: odo,
        );
    if (!mounted) return;
    if (started) {
      ref.invalidate(_phase0BootstrapProvider);
      context.push(AppRoutes.recording);
    }
  }

  Future<void> _resumeRecoveredTrip() async {
    final resumed =
        await ref.read(tripRecorderProvider.notifier).resumeRecoveredTrip();
    if (!mounted) return;
    if (resumed) {
      context.push(AppRoutes.recording);
    }
  }

  Future<void> _finishRecoveredTrip() async {
    final tripId = await ref
        .read(tripRecorderProvider.notifier)
        .finishRecoveredTripForEndForm();
    if (!mounted || tripId == null) return;
    context.push('/end-trip/$tripId');
  }

  Future<void> _abortRecoveredTrip() async {
    await ref.read(tripRecorderProvider.notifier).abortActiveOrRecoveredTrip();
    if (!mounted) return;
    ref.invalidate(_phase0BootstrapProvider);
  }

  @override
  Widget build(BuildContext context) {
    final bootstrapAsync = ref.watch(_phase0BootstrapProvider);
    final recorderState = ref.watch(tripRecorderProvider);

    return ResponsiveScaffold(
      appBar: AppBar(
        title: const Text('EVSense Logger v1'),
        actions: [
          IconButton(
            tooltip: 'ประวัติทริป',
            onPressed: () => context.push(AppRoutes.history),
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'ตรวจสิทธิ์ระบบ',
            onPressed: () => context.push(AppRoutes.permissions),
            icon: const Icon(Icons.shield_outlined),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (recorderState.hasRecoveredTrip) ...[
            _CrashRecoveryCard(
              trip: recorderState.recoveredTrip!,
              savedPoints: recorderState.savedPointCount,
              gpsDistanceKm: recorderState.gpsDistanceKm,
              onResume: _resumeRecoveredTrip,
              onFinishEndTrip: _finishRecoveredTrip,
              onAbort: _abortRecoveredTrip,
            ),
            const SizedBox(height: 12),
          ],
          if (recorderState.isRecording) ...[
            _ActiveRecordingBanner(
              elapsedSec: recorderState.elapsedSec,
              gpsDistanceKm: recorderState.gpsDistanceKm,
              pointCount: recorderState.totalPointCount,
              onOpenHud: () => context.push(AppRoutes.recording),
            ),
            const SizedBox(height: 12),
          ],
          if (recorderState.errorMessage != null) ...[
            _ErrorBanner(
              message: recorderState.errorMessage!,
              onDismiss: () =>
                  ref.read(tripRecorderProvider.notifier).clearError(),
            ),
            const SizedBox(height: 12),
          ],
          _Phase1TestHarnessCard(
            socController: _socController,
            odoController: _odoController,
            permissionNotice: _permissionNotice,
            isBusy: recorderState.phase == TripRecorderPhase.starting ||
                recorderState.phase == TripRecorderPhase.stopping ||
                recorderState.isRecording,
            onRequestPermissions: _requestTelemetryPermissions,
            onStartRecording: _startTestTrip,
          ),
          const SizedBox(height: 12),
          bootstrapAsync.when(
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (error, _) => Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ไม่สามารถเปิดฐานข้อมูล evsense.db ได้',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('$error'),
                  ],
                ),
              ),
            ),
            data: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DiagnosticsCard(diagnostics: data.diagnostics),
                const SizedBox(height: 12),
                _SeedCard(
                  vehicle: data.defaultVehicle,
                  driver: data.defaultDriver,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.permissions),
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('หน้าตรวจสิทธิ์'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.recording),
                icon: const Icon(Icons.sensors_rounded),
                label: const Text('หน้า HUD'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.history),
                icon: const Icon(Icons.folder_zip_outlined),
                label: const Text('ประวัติทริป (Phase 3)'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CrashRecoveryCard extends StatelessWidget {
  const _CrashRecoveryCard({
    required this.trip,
    required this.savedPoints,
    required this.gpsDistanceKm,
    required this.onResume,
    required this.onFinishEndTrip,
    required this.onAbort,
  });

  final Trip trip;
  final int savedPoints;
  final double gpsDistanceKm;
  final VoidCallback onResume;
  final VoidCallback onFinishEndTrip;
  final VoidCallback onAbort;

  @override
  Widget build(BuildContext context) {
    final shortId =
        trip.tripId.length >= 6 ? trip.tripId.substring(0, 6) : trip.tripId;

    return Card(
      color: AppColors.warningSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.warning),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.restore_rounded, color: AppColors.warning),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'พบทริปที่ยังบันทึกค้างอยู่ (Crash Recovery)',
                    style: TextStyle(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'รหัสทริป #$shortId • เริ่มที่ ${trip.startSoc.toStringAsFixed(1)}% / '
              '${trip.startOdoKm.toStringAsFixed(1)} กม. • เก็บแล้ว $savedPoints จุด '
              '(${gpsDistanceKm.toStringAsFixed(2)} กม.)',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onResume,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('บันทึกต่อ'),
                ),
                OutlinedButton.icon(
                  onPressed: onFinishEndTrip,
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('ปิดทริปและกรอกค่าปลายทาง'),
                ),
                TextButton(
                  onPressed: onAbort,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  child: const Text('ยกเลิกทริป'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveRecordingBanner extends StatelessWidget {
  const _ActiveRecordingBanner({
    required this.elapsedSec,
    required this.gpsDistanceKm,
    required this.pointCount,
    required this.onOpenHud,
  });

  final int elapsedSec;
  final double gpsDistanceKm;
  final int pointCount;
  final VoidCallback onOpenHud;

  @override
  Widget build(BuildContext context) {
    final minutes = elapsedSec ~/ 60;
    final seconds = elapsedSec % 60;
    final timeStr =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';

    return Card(
      color: AppColors.primarySurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.primary),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'กำลังบันทึกทริปในพื้นหลัง',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '$timeStr • ${gpsDistanceKm.toStringAsFixed(2)} กม. • $pointCount จุด',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: onOpenHud,
              icon: const Icon(Icons.speed_rounded),
              label: const Text('เปิดหน้า HUD'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.dangerSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.danger),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.danger),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: AppColors.danger),
              ),
            ),
            IconButton(
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded, color: AppColors.danger),
            ),
          ],
        ),
      ),
    );
  }
}

class _Phase1TestHarnessCard extends StatelessWidget {
  const _Phase1TestHarnessCard({
    required this.socController,
    required this.odoController,
    required this.permissionNotice,
    required this.isBusy,
    required this.onRequestPermissions,
    required this.onStartRecording,
  });

  final TextEditingController socController;
  final TextEditingController odoController;
  final String? permissionNotice;
  final bool isBusy;
  final VoidCallback onRequestPermissions;
  final VoidCallback onStartRecording;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Phase 1 Engine',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                const Text(
                  'Foreground Service • 1 Hz GPS + Accel • 5s Batch SQLite',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'ทดสอบระบบบันทึกทริปพื้นหลัง',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 360;
                final socField = TextField(
                  controller: socController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: '% แบตเริ่มต้น (SoC)',
                    suffixText: '%',
                  ),
                );
                final odoField = TextField(
                  controller: odoController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'เลขไมล์เริ่มต้น',
                    suffixText: 'กม.',
                  ),
                );

                if (isCompact) {
                  return Column(
                    children: [
                      socField,
                      const SizedBox(height: 10),
                      odoField,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: socField),
                    const SizedBox(width: 12),
                    Expanded(child: odoField),
                  ],
                );
              },
            ),
            if (permissionNotice != null) ...[
              const SizedBox(height: 10),
              Text(
                permissionNotice!,
                style: const TextStyle(
                  color: AppColors.secondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRequestPermissions,
              icon: const Icon(Icons.my_location_rounded),
              label: const Text('ขอสิทธิ์ Location (2 ขั้น) + Notification'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: isBusy ? null : onStartRecording,
              icon: const Icon(Icons.play_circle_outline_rounded),
              label: const Text('เริ่มบันทึกทริป (Start Recording)'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiagnosticsCard extends StatelessWidget {
  const _DiagnosticsCard({required this.diagnostics});

  final DatabaseDiagnostics diagnostics;

  @override
  Widget build(BuildContext context) {
    final isWal = diagnostics.journalMode.toLowerCase() == 'wal';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SQLite Status (evsense.db)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _KeyValueRow(
              label: 'Journal Mode',
              value: diagnostics.journalMode.toUpperCase(),
              valueColor: isWal ? AppColors.primary : AppColors.warning,
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'Foreign Keys',
              value: diagnostics.foreignKeysEnabled ? 'ON' : 'OFF',
              valueColor: diagnostics.foreignKeysEnabled
                  ? AppColors.primary
                  : AppColors.danger,
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'Busy Timeout',
              value: '${diagnostics.busyTimeoutMs} ms',
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'Tables Seeded',
              value:
                  '${diagnostics.vehicleCount} vehicle • ${diagnostics.driverCount} driver • ${diagnostics.tripCount} trips',
            ),
          ],
        ),
      ),
    );
  }
}

class _SeedCard extends StatelessWidget {
  const _SeedCard({required this.vehicle, required this.driver});

  final Vehicle? vehicle;
  final Driver? driver;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ข้อมูลตั้งต้น (Seed Data)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _KeyValueRow(
              label: 'ผู้ขับขี่เริ่มต้น',
              value: driver?.displayName ?? 'ไม่พบข้อมูล',
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'รุ่นรถกรณีศึกษา',
              value: vehicle?.displayLabel ?? 'ไม่พบข้อมูล',
            ),
            if (vehicle != null) ...[
              const Divider(height: 16),
              _KeyValueRow(
                label: 'แบตเตอรี่ / ระยะทาง',
                value:
                    '${vehicle!.batteryKwh} kWh (${vehicle!.batteryType ?? '-'}) • ${vehicle!.ratedRangeKm?.toStringAsFixed(0) ?? '-'} กม. (${vehicle!.rangeStandard ?? '-'})',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
