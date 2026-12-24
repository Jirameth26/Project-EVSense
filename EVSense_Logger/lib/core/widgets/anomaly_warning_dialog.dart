import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/utils/number_format_utils.dart';
import 'package:evsense/core/utils/trip_validators.dart';
import 'package:evsense/core/widgets/status_badge.dart';

/// Soft Warning confirmation dialog shown before saving when a trip triggers
/// `ODO_GPS_MISMATCH` or `LOW_GPS_POINTS`.
///
/// Warns without blocking: returns `true` if the user chooses "บันทึกอยู่ดี",
/// or `false` if they choose "กลับไปแก้ไข" (or dismiss the dialog).
Future<bool> showTripAnomalyWarningDialog(
  BuildContext context, {
  required TripEvaluation evaluation,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _TripAnomalyWarningDialog(
      evaluation: evaluation,
    ),
  );
  return result == true;
}

class _TripAnomalyWarningDialog extends StatelessWidget {
  const _TripAnomalyWarningDialog({required this.evaluation});

  final TripEvaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final anomalyFlags = <String>[
      if (evaluation.isOdoGpsMismatch) 'ODO_GPS_MISMATCH',
      if (evaluation.isLowGpsPoints) 'LOW_GPS_POINTS',
    ];

    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.warning, width: 1.5),
      ),
      title: const Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 26,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'ตรวจพบค่าผิดปกติ',
              style: TextStyle(
                color: AppColors.warning,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (evaluation.isOdoGpsMismatch) ...[
              Text(
                'ระยะทางจากเลขไมล์ (${NumberFormatUtils.formatOdo(evaluation.odoDistanceKm)}) '
                'ต่างจากระยะ GPS (${NumberFormatUtils.formatCompact(evaluation.gpsDistanceKm ?? 0.0, maxDecimals: 1)} กม.) '
                'มากผิดปกติ กรุณาตรวจสอบเลขไมล์อีกครั้ง',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              if (evaluation.isLowGpsPoints) const SizedBox(height: 10),
            ],
            if (evaluation.isLowGpsPoints)
              Text(
                'จำนวนจุด GPS ที่บันทึกได้มีเพียง ${evaluation.pointCount} จุด '
                '(น้อยกว่า ${TripValidators.lowGpsPointsThreshold} จุด) '
                'ข้อมูลเส้นทางอาจไม่สมบูรณ์',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final flag in anomalyFlags)
                  StatusBadge(label: flag, tone: StatusTone.warning),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'หากยืนยันบันทึก ทริปนี้จะถูกติดป้ายเตือนและไม่ถูกนับรวมในเป้าหมายทริปคุณภาพดี (VALID)',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('anomaly_dialog_back_button'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => Navigator.of(context).pop(false),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('กลับไปแก้ไข', maxLines: 1),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                key: const ValueKey('anomaly_dialog_save_anyway_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.warning,
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('บันทึกอยู่ดี', maxLines: 1),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
