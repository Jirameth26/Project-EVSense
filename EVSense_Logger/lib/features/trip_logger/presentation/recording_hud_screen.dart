import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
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
    final tripId = await ref
        .read(tripRecorderProvider.notifier)
        .stopTripForEndForm();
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
                  borderRadius: BorderRadius.circular(AppColors.cardRadius),
                  side: const BorderSide(color: AppColors.warning, width: 1),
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
            const SizedBox(height: 10),
            _PrimaryHeroMetricCard(
              distanceValue: state.gpsDistanceKm.toStringAsFixed(1),
              elapsedValue: formatDuration(state.elapsedSec),
            ),
            const SizedBox(height: 10),
            _LiveTelemetryGrid(state: state),
            const SizedBox(height: 14),
            if (state.isRecording || isStopping) ...[
              HoldToConfirmButton(
                key: const ValueKey('hud_hold_stop_button'),
                label: isStopping
                    ? 'กำลังบันทึกข้อมูลชุดสุดท้าย...'
                    : 'หยุดบันทึกและปิดทริป',
                subtitle: 'กดค้างไว้ 2 วินาที เพื่อหยุดบันทึก',
                icon: Icons.stop_circle_rounded,
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                enabled: !isStopping,
                onConfirmed: () => _handleStopConfirmed(context, ref),
              ),
              const SizedBox(height: 10),
              HoldToConfirmButton(
                key: const ValueKey('hud_hold_abort_button'),
                label: 'ยกเลิกทริป',
                subtitle: 'กดค้างไว้ 2 วินาที เพื่อยกเลิกทริปนี้',
                icon: Icons.cancel_outlined,
                backgroundColor: const Color(0xFFDC2626),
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
    final (
      Color color,
      Color bg,
      IconData icon,
      String label,
    ) = switch (state.gpsProviderStatus) {
      GpsProviderStatus.ok => (
        AppColors.primaryDark,
        AppColors.primarySurface,
        Icons.gps_fixed_rounded,
        'GPS พร้อม (${state.accuracyM?.toStringAsFixed(0) ?? '-'} ม.)',
      ),
      GpsProviderStatus.lowAccuracy => (
        AppColors.warningDark,
        AppColors.warningSurface,
        Icons.gps_not_fixed_rounded,
        'GPS LOW_ACCURACY (${state.accuracyM?.toStringAsFixed(0) ?? '-'} ม.)',
      ),
      _ => (
        AppColors.dangerDark,
        AppColors.dangerSurface,
        Icons.gps_off_rounded,
        'กำลังรอสัญญาณ GPS (NO_FIX)',
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryHeroMetricCard extends StatelessWidget {
  const _PrimaryHeroMetricCard({
    required this.distanceValue,
    required this.elapsedValue,
  });

  final String distanceValue;
  final String elapsedValue;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ระยะทาง GPS สะสม',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    distanceValue,
                    style: const TextStyle(
                      fontSize: 58,
                      height: 1.05,
                      letterSpacing: -1.0,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'กม.',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(height: 1),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'เวลาที่ผ่านไป',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Text(
                        'HH:MM:SS',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      elapsedValue,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 34,
                        height: 1.05,
                        letterSpacing: -1.0,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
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
    final speedText = state.speedKmh != null
        ? state.speedKmh!.toStringAsFixed(0)
        : '—';
    final accelText = !state.isGyroAvailable
        ? 'NULL'
        : state.accelMagRms != null
        ? state.accelMagRms!.toStringAsFixed(2)
        : '...';
    final gpsOk = state.gpsProviderStatus == GpsProviderStatus.ok;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _SmallMetricCard(
                  icon: Icons.speed_rounded,
                  label: 'ความเร็ว',
                  value: speedText,
                  unit: 'กม./ชม.',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _SmallMetricCard(
                  icon: Icons.vibration_rounded,
                  label: 'แรงสั่นสะเทือน',
                  value: accelText,
                  unit: 'Accel RMS (m/s²)',
                  valueColor: state.isGyroAvailable
                      ? AppColors.textPrimary
                      : AppColors.warningDark,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          key: const ValueKey('hud_status_bar'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: AppColors.cardShadow,
          ),
          child: Row(
            children: [
              Expanded(
                child: _StatusItem(
                  label: 'GPS',
                  value: gpsOk ? 'OK' : '!',
                  color: gpsOk ? AppColors.primaryDark : AppColors.warningDark,
                ),
              ),
              Expanded(
                child: _StatusItem(
                  label: 'Accel',
                  value: state.isGyroAvailable ? 'OK' : 'NULL',
                  color: state.isGyroAvailable
                      ? AppColors.primaryDark
                      : AppColors.warningDark,
                ),
              ),
              Expanded(
                flex: 2,
                child: _StatusItem(
                  label: 'บันทึกข้อมูลแล้ว',
                  value:
                      '${state.savedPointCount} จุด (+${state.pendingPointCount})',
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SmallMetricCard extends StatelessWidget {
  const _SmallMetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    this.valueColor = AppColors.textPrimary,
  });

  final IconData icon;
  final String label;
  final String value;
  final String unit;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 30,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: valueColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              unit,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusItem extends StatelessWidget {
  const _StatusItem({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
