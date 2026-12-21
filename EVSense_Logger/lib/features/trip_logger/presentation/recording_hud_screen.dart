import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/breakpoints.dart';
import 'package:evsense/core/utils/geo_utils.dart';
import 'package:evsense/core/utils/number_format_utils.dart';
import 'package:evsense/core/widgets/hold_to_confirm_button.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/core/widgets/status_badge.dart';
import 'package:evsense/features/profile/application/profile_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';

class RecordingHudScreen extends ConsumerWidget {
  const RecordingHudScreen({super.key});

  static String formatDuration(int totalSeconds) {
    final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
    final hours = safeSeconds ~/ 3600;
    final minutes = (safeSeconds % 3600) ~/ 60;
    final seconds = safeSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _handleStopConfirmed(BuildContext context, WidgetRef ref) async {
    final tripId =
        await ref.read(tripRecorderProvider.notifier).stopTripForEndForm();
    if (!context.mounted) return;
    if (tripId != null) {
      context.go('/end-trip/$tripId');
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> _handleAbortConfirmed(
    BuildContext context,
    WidgetRef ref,
  ) async {
    await ref.read(tripRecorderProvider.notifier).abortActiveOrRecoveredTrip();
    if (!context.mounted) return;
    context.go('/');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(tripRecorderProvider);
    final profileState = ref.watch(profileProvider);
    final isStopping = state.phase == TripRecorderPhase.stopping;
    final trip = state.activeTrip;

    return WithForegroundTask(
      child: ResponsiveScaffold(
        appBar: AppBar(
          title: const Text('กำลังบันทึกทริป'),
          actions: [
            if (state.isRecording)
              const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Center(
                  child: StatusBadge(
                    label: 'REC',
                    tone: StatusTone.danger,
                    icon: Icons.fiber_manual_record_rounded,
                  ),
                ),
              ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.isIdleAlertActive) ...[
              Card(
                color: AppColors.warningSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppColors.warning, width: 1.5),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.notifications_active_rounded,
                        color: AppColors.warning,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'ถึงที่หมายแล้วหรือยัง? รถหยุดนิ่งต่อเนื่องเกิน 10 นาที กดค้างปุ่มด้านล่างเพื่อปิดทริป',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            _GpsStatusHeader(state: state),
            if (trip != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StatusBadge(
                    label:
                        'ผู้ขับ: ${profileState.displayLabelForDriverId(trip.driverId)}',
                    tone: StatusTone.neutral,
                    icon: Icons.person_outline_rounded,
                  ),
                  StatusBadge(
                    label:
                        'เริ่ม ${NumberFormatUtils.formatSoc(trip.startSoc)} • ${NumberFormatUtils.formatOdo(trip.startOdoKm)}',
                    tone: StatusTone.info,
                    icon: Icons.battery_charging_full_rounded,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = AppBreakpoints.isExpanded(constraints.maxWidth);
                final timeCard = _PrimaryMetricCard(
                  label: 'เวลาที่ผ่านไป',
                  value: formatDuration(state.elapsedSec),
                  unit: 'HH:MM:SS',
                  accentColor: AppColors.textPrimary,
                );
                final distanceCard = _PrimaryMetricCard(
                  label: 'ระยะทาง GPS สะสม',
                  value: state.gpsDistanceKm.toStringAsFixed(2),
                  unit: 'กิโลเมตร',
                  accentColor: AppColors.primary,
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: timeCard),
                      const SizedBox(width: 12),
                      Expanded(child: distanceCard),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    timeCard,
                    const SizedBox(height: 12),
                    distanceCard,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            _LiveTelemetryGrid(state: state),
            const SizedBox(height: 18),
            if (state.isRecording || isStopping) ...[
              HoldToConfirmButton(
                key: const ValueKey('hud_hold_stop_button'),
                label: isStopping
                    ? 'กำลังบันทึกข้อมูลชุดสุดท้าย...'
                    : 'หยุดบันทึกและปิดทริป',
                subtitle: 'กดค้างไว้ 2 วินาที เพื่อหยุดบันทึก',
                icon: Icons.stop_circle_rounded,
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
                enabled: !isStopping,
                onConfirmed: () => _handleStopConfirmed(context, ref),
              ),
              const SizedBox(height: 12),
              HoldToConfirmButton(
                key: const ValueKey('hud_hold_abort_button'),
                label: 'ยกเลิกทริป',
                subtitle: 'กดค้างไว้ 2 วินาที เพื่อยกเลิกทริปนี้',
                icon: Icons.cancel_outlined,
                backgroundColor: AppColors.danger,
                outlined: true,
                enabled: !isStopping,
                onConfirmed: () => _handleAbortConfirmed(context, ref),
              ),
            ] else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'ยังไม่มีทริปที่กำลังบันทึกในขณะนี้',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'กรุณากลับไปหน้าแรกเพื่อกรอกค่าหน้าปัดและกดเริ่มบันทึกทริป',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => context.go('/'),
                        icon: const Icon(Icons.home_outlined),
                        label: const Text('กลับหน้าแรก'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GpsStatusHeader extends StatelessWidget {
  const _GpsStatusHeader({required this.state});

  final TripRecorderState state;

  @override
  Widget build(BuildContext context) {
    final (Color color, Color bg, IconData icon, String label) =
        switch (state.gpsProviderStatus) {
      GpsProviderStatus.ok => (
          AppColors.primary,
          AppColors.primarySurface,
          Icons.gps_fixed_rounded,
          'GPS พร้อม (${state.accuracyM?.toStringAsFixed(1) ?? '-'} ม.)',
        ),
      GpsProviderStatus.lowAccuracy => (
          AppColors.warning,
          AppColors.warningSurface,
          Icons.gps_not_fixed_rounded,
          'GPS LOW_ACCURACY (${state.accuracyM?.toStringAsFixed(1) ?? '-'} ม.)',
        ),
      _ => (
          AppColors.danger,
          AppColors.dangerSurface,
          Icons.gps_off_rounded,
          'กำลังรอสัญญาณ GPS (NO_FIX)',
        ),
    };

    return Card(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrimaryMetricCard extends StatelessWidget {
  const _PrimaryMetricCard({
    required this.label,
    required this.value,
    required this.unit,
    required this.accentColor,
  });

  final String label;
  final String value;
  final String unit;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 44,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: accentColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              unit,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveTelemetryGrid extends StatelessWidget {
  const _LiveTelemetryGrid({required this.state});

  final TripRecorderState state;

  @override
  Widget build(BuildContext context) {
    final speedKmhText = state.speedKmh != null
        ? '${state.speedKmh!.toStringAsFixed(1)} กม./ชม.'
        : '— กม./ชม.';
    final accelText = !state.isGyroAvailable
        ? 'NULL (ไม่มี Gyro)'
        : state.accelMagRms != null
            ? '${state.accelMagRms!.toStringAsFixed(3)} m/s²'
            : 'รอค่าเซ็นเซอร์...';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ข้อมูลการบันทึกสด',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 2),
            const Text(
              'เซ็นเซอร์ • SQLite (ทุก 5 วิ)',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            _HudInfoRow(
              icon: Icons.speed_rounded,
              label: 'ความเร็วปัจจุบัน',
              value: speedKmhText,
            ),
            const Divider(height: 18),
            _HudInfoRow(
              icon: Icons.vibration_rounded,
              label: 'แรงสั่นสะเทือน',
              subLabel: 'Accelerometer RMS',
              value: accelText,
              valueColor: state.isGyroAvailable
                  ? AppColors.textPrimary
                  : AppColors.warning,
            ),
            const Divider(height: 18),
            _HudInfoRow(
              icon: Icons.storage_rounded,
              label: 'บันทึกข้อมูลแล้ว',
              subLabel: 'SQLite',
              value: '${state.savedPointCount} จุด',
              subValue: '(รอ Flush ${state.pendingPointCount})',
              valueColor: AppColors.primary,
            ),
          ],
        ),
      ),
    );
  }
}

class _HudInfoRow extends StatelessWidget {
  const _HudInfoRow({
    required this.icon,
    required this.label,
    this.subLabel,
    required this.value,
    this.subValue,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String? subLabel;
  final String value;
  final String? subValue;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 19, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                    ),
              ),
              if (subLabel != null)
                Text(
                  subLabel!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14.5,
                  color: valueColor ?? AppColors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (subValue != null)
                Text(
                  subValue!,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
