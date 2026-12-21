import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/features/trip_history/application/trip_export_service.dart';

/// Opens the Export Options bottom sheet for [trips] and returns the
/// [TripExportResult] if an export was executed, or `null` if cancelled.
Future<TripExportResult?> showExportOptionsSheet(
  BuildContext context, {
  required List<Trip> trips,
}) {
  return showModalBottomSheet<TripExportResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => ExportOptionsSheet(trips: trips),
  );
}

class ExportOptionsSheet extends ConsumerStatefulWidget {
  const ExportOptionsSheet({
    super.key,
    required this.trips,
    this.existingPhotoCountOverride,
  });

  final List<Trip> trips;

  /// Optional override for widget tests that don't create files on disk.
  final int? existingPhotoCountOverride;

  @override
  ConsumerState<ExportOptionsSheet> createState() => _ExportOptionsSheetState();
}

class _ExportOptionsSheetState extends ConsumerState<ExportOptionsSheet> {
  late final int _photoCount;
  late bool _includePhotos;
  bool _isExporting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _photoCount = widget.existingPhotoCountOverride ??
        TripExportService.countExistingPhotos(widget.trips);
    _includePhotos = _photoCount > 0;
  }

  Future<void> _startExport() async {
    setState(() {
      _isExporting = true;
      _errorMessage = null;
    });

    try {
      final result = await ref.read(tripExportServiceProvider).exportAndShare(
            trips: widget.trips,
            includePhotos: _includePhotos && _photoCount > 0,
          );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _errorMessage = 'ไม่สามารถสร้างไฟล์ .zip ได้: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalPoints = widget.trips.fold<int>(
      0,
      (sum, trip) => sum + trip.pointCount,
    );
    final pointsText = NumberFormat('#,##0').format(totalPoints);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.secondarySurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.folder_zip_outlined,
                      color: AppColors.secondary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ส่งออกข้อมูลทริป (.zip)',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.trips.length} ทริป • $pointsText จุดข้อมูล 1 Hz',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Material(
                color: AppColors.background,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: SwitchListTile(
                  key: const ValueKey('export_include_photos_switch'),
                  value: _includePhotos,
                  onChanged: (_isExporting || _photoCount == 0)
                      ? null
                      : (value) => setState(() => _includePhotos = value),
                  activeThumbColor: AppColors.secondary,
                  title: const Text(
                    'รวมรูปถ่ายหน้าปัดในไฟล์ .zip',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    _photoCount > 0
                        ? 'มีรูปถ่าย $_photoCount รูป (ปิดเพื่อส่งเฉพาะ CSV ขนาดเล็กเหมาะสำหรับส่งทาง LINE)'
                        : 'ไม่มีรูปถ่ายหน้าปัดในทริปที่เลือก (ส่งออกเฉพาะไฟล์ CSV)',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.secondarySurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.secondary.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _includePhotos && _photoCount > 0
                      ? 'ภายในไฟล์: trips_summary.csv, telemetry/trip_<id>.csv และ photos/ ($_photoCount รูป)'
                      : 'ภายในไฟล์: trips_summary.csv และ telemetry/trip_<id>.csv (เฉพาะ CSV พร้อมใช้งานใน Python/Pandas)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('export_confirm_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.secondary,
                  minimumSize: const Size(0, 54),
                ),
                onPressed: _isExporting ? null : _startExport,
                icon: _isExporting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.share_rounded),
                label: Text(
                  _isExporting
                      ? 'กำลังบีบอัดไฟล์ .zip...'
                      : 'สร้างและแชร์ไฟล์ .zip',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _isExporting ? null : () => Navigator.pop(context),
                child: const Text('ยกเลิก'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
