import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/breakpoints.dart';
import 'package:evsense/core/utils/geo_utils.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';

class RecordingHudScreen extends ConsumerWidget {
  const RecordingHudScreen({super.key});

  String _formatDuration(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmStop(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('หยุดบันทึกทริป?'),
        content: const Text(
          'ระบบจะบันทึกข้อมูลพิกัดชุดสุดท้ายลง SQLite และพาไปหน้ากรอกค่าหน้าปัดปลายทาง',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('บันทึกต่อ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('หยุดและปิดทริป'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final tripId =
        await ref.read(tripRecorderProvider.notifier).stopTripForEndForm();
    if (!context.mounted) return;
    if (tripId != null) {
      context.go('/end-trip/$tripId');
    } else {
      context.pop();
    }
  }

  Future<void> _confirmAbort(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ยกเลิกทริปนี้?'),
        content: const Text(
          'ทริปจะถูกบันทึกสถานะเป็น ABORTED และหยุด Foreground Service ทันที',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('ไม่ยกเลิก'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('ยืนยันยกเลิกทริป'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    await ref.read(tripRecorderProvider.notifier).abortActiveOrRecoveredTrip();
    if (!context.mounted) return;
    context.go('/');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(tripRecorderProvider);

    return WithForegroundTask(
      child: ResponsiveScaffold(
        appBar: AppBar(
          title: const Text('กำลังบันทึกทริป (HUD)'),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.isIdleAlertActive) ...[
              Card(
                color: AppColors.warningSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppColors.warning),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        color: AppColors.warning,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'ถึงที่หมายแล้วหรือยัง? รถหยุดนิ่งต่อเนื่องเกิน 10 นาที',
                          style: TextStyle(
                            color: AppColors.warning,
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
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = AppBreakpoints.isExpanded(constraints.maxWidth);
                final timeCard = _MetricCard(
                  label: 'เวลาที่ผ่านไป',
                  value: _formatDuration(state.elapsedSec),
                  unit: 'HH:MM:SS',
                );
                final distanceCard = _MetricCard(
                  label: 'ระยะทาง GPS สะสม',
                  value: state.gpsDistanceKm.toStringAsFixed(2),
                  unit: 'กม.',
                );

                if (isWide) {
                  return Row(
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
            _SensorDetailsCard(state: state),
            const SizedBox(height: 16),
            if (state.isRecording) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _confirmStop(context, ref),
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('หยุดบันทึกและปิดทริป'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                ),
                onPressed: () => _confirmAbort(context, ref),
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('ยกเลิกทริป (Abort)'),
              ),
            ] else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'ยังไม่มีทริปที่กำลังบันทึกในขณะนี้ กรุณากดเริ่มบันทึกทริปจากหน้าแรก',
                    style: Theme.of(context).textTheme.bodyMedium,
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
    final (Color color, Color bg, String label) =
        switch (state.gpsProviderStatus) {
      GpsProviderStatus.ok => (
          AppColors.primary,
          AppColors.primarySurface,
          'GPS พร้อม (${state.accuracyM?.toStringAsFixed(1) ?? '-'} ม.)',
        ),
      GpsProviderStatus.lowAccuracy => (
          AppColors.warning,
          AppColors.warningSurface,
          'GPS ความแม่นยำต่ำ (${state.accuracyM?.toStringAsFixed(1) ?? '-'} ม.)',
        ),
      _ => (
          AppColors.danger,
          AppColors.dangerSurface,
          'กำลังรอสัญญาณ GPS (NO_FIX)',
        ),
    };

    return Card(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.gps_fixed_rounded, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              unit,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SensorDetailsCard extends StatelessWidget {
  const _SensorDetailsCard({required this.state});

  final TripRecorderState state;

  @override
  Widget build(BuildContext context) {
    final speedKmhText = state.speedKmh != null
        ? '${state.speedKmh!.toStringAsFixed(1)} กม./ชม.'
        : '-';
    final accelText = !state.isGyroAvailable
        ? 'ไม่มี Gyroscope (NULL Fallback)'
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
              'สถานะเซ็นเซอร์และ SQLite (Batch 5 วินาที)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _HudInfoRow(
              label: 'จุดที่บันทึกลง SQLite แล้ว',
              value:
                  '${state.savedPointCount} จุด (รอ Flush ${state.pendingPointCount})',
            ),
            const Divider(height: 16),
            _HudInfoRow(
              label: 'ความเร็ว GPS ปัจจุบัน',
              value: speedKmhText,
            ),
            const Divider(height: 16),
            _HudInfoRow(
              label: 'UserAccelerometer RMS',
              value: accelText,
              valueColor: state.isGyroAvailable
                  ? AppColors.textPrimary
                  : AppColors.warning,
            ),
          ],
        ),
      ),
    );
  }
}

class _HudInfoRow extends StatelessWidget {
  const _HudInfoRow({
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
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
