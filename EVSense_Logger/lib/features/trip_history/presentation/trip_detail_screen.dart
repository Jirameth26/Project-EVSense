import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/breakpoints.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/database/models/vehicle.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/utils/dashboard_photo_service.dart';
import 'package:evsense/core/utils/number_format_utils.dart';
import 'package:evsense/core/utils/trip_validators.dart';
import 'package:evsense/core/widgets/anomaly_warning_dialog.dart';
import 'package:evsense/core/widgets/dashboard_photo_card.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/core/widgets/stable_chip_tile.dart';
import 'package:evsense/core/widgets/status_badge.dart';
import 'package:evsense/features/trip_history/application/trip_history_notifier.dart';
import 'package:evsense/features/trip_history/presentation/export_options_sheet.dart';
import 'package:evsense/features/trip_history/presentation/photo_viewer_dialog.dart';
import 'package:evsense/features/trip_logger/application/end_trip_preferences_service.dart';
import 'package:evsense/features/trip_logger/presentation/home_pre_trip_screen.dart';
import 'package:evsense/features/trip_logger/presentation/recording_hud_screen.dart';

class TripDetailContext {
  const TripDetailContext({
    required this.trip,
    required this.vehicle,
    required this.driverLabel,
    required this.stats,
  });

  final Trip trip;
  final Vehicle vehicle;
  final String driverLabel;
  final TripTelemetryDetailedStats stats;
}

final tripDetailContextProvider =
    FutureProvider.autoDispose.family<TripDetailContext?, String>(
  (ref, tripId) async {
    final tripRepo = ref.watch(tripRepositoryProvider);
    final vehicleRepo = ref.watch(vehicleRepositoryProvider);
    final driverRepo = ref.watch(driverRepositoryProvider);
    final telemetryRepo = ref.watch(telemetryRepositoryProvider);

    final trip = await tripRepo.getById(tripId);
    if (trip == null) return null;

    final vehicle = await vehicleRepo.getById(trip.vehicleId) ??
        DefaultSeedData.omodaC5Ev2026MaxPlus;
    final driver = await driverRepo.getById(trip.driverId);
    final stats = await telemetryRepo.getDetailedStats(tripId);

    return TripDetailContext(
      trip: trip,
      vehicle: vehicle,
      driverLabel: driver?.uiLabel ?? trip.driverId,
      stats: stats,
    );
  },
);

class TripDetailScreen extends ConsumerStatefulWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends ConsumerState<TripDetailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _startSocController = TextEditingController();
  final _endSocController = TextEditingController();
  final _startOdoController = TextEditingController();
  final _endOdoController = TextEditingController();
  final _dashKwhController = TextEditingController();
  final _notesController = TextEditingController();

  bool _isEditing = false;
  bool _isSaving = false;
  bool _hasAttemptedSubmit = false;
  bool _isCapturingStartPhoto = false;
  bool _isCapturingEndPhoto = false;
  String? _hardErrorBanner;

  String _driveMode = EndTripChipPrefs.defaultDriveMode;
  String _acSetting = EndTripChipPrefs.defaultAcSetting;
  int _passengers = EndTripChipPrefs.defaultPassengers;
  bool _isRaining = false;
  bool _isHeavyTraffic = false;
  bool _isHilly = false;
  bool _hasAuxLoad = false;

  String? _editStartPhotoPath;
  String? _editEndPhotoPath;
  final List<String> _newlyCapturedPaths = [];
  final List<String> _pathsToDeleteOnSave = [];

  bool get _isNormalEnvironment =>
      !_isRaining && !_isHeavyTraffic && !_isHilly && !_hasAuxLoad;

  @override
  void initState() {
    super.initState();
    _startSocController.addListener(_onEditFieldChanged);
    _endSocController.addListener(_onEditFieldChanged);
    _startOdoController.addListener(_onEditFieldChanged);
    _endOdoController.addListener(_onEditFieldChanged);
  }

  @override
  void dispose() {
    _startSocController.removeListener(_onEditFieldChanged);
    _endSocController.removeListener(_onEditFieldChanged);
    _startOdoController.removeListener(_onEditFieldChanged);
    _endOdoController.removeListener(_onEditFieldChanged);
    _startSocController.dispose();
    _endSocController.dispose();
    _startOdoController.dispose();
    _endOdoController.dispose();
    _dashKwhController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _onEditFieldChanged() {
    if (!mounted || !_isEditing) return;
    setState(() {
      _hardErrorBanner = null;
    });
    if (_hasAttemptedSubmit) {
      _formKey.currentState?.validate();
    }
  }

  void _enterEditMode(Trip trip) {
    _startSocController.text = NumberFormatUtils.formatPlain(trip.startSoc);
    _endSocController.text =
        trip.endSoc != null ? NumberFormatUtils.formatPlain(trip.endSoc!) : '';
    _startOdoController.text = NumberFormatUtils.formatPlain(trip.startOdoKm);
    _endOdoController.text = trip.endOdoKm != null
        ? NumberFormatUtils.formatPlain(trip.endOdoKm!)
        : '';
    _dashKwhController.text = trip.dashKwh100km != null
        ? NumberFormatUtils.formatPlain(trip.dashKwh100km!)
        : '';
    _notesController.text = trip.notes ?? '';

    _newlyCapturedPaths.clear();
    _pathsToDeleteOnSave.clear();

    setState(() {
      _driveMode = trip.driveMode ?? EndTripChipPrefs.defaultDriveMode;
      _acSetting = trip.acSetting ?? EndTripChipPrefs.defaultAcSetting;
      _passengers = trip.passengers ?? EndTripChipPrefs.defaultPassengers;
      _isRaining = trip.isRaining;
      _isHeavyTraffic = trip.isHeavyTraffic;
      _isHilly = trip.isHilly;
      _hasAuxLoad = trip.hasAuxLoad;
      _editStartPhotoPath = trip.startPhotoPath;
      _editEndPhotoPath = trip.endPhotoPath;
      _hasAttemptedSubmit = false;
      _hardErrorBanner = null;
      _isEditing = true;
    });
  }

  Future<void> _cancelEditMode() async {
    final photoService = ref.read(dashboardPhotoServiceProvider);
    for (final path in _newlyCapturedPaths) {
      await photoService.deletePhoto(path);
    }
    _newlyCapturedPaths.clear();
    _pathsToDeleteOnSave.clear();
    if (!mounted) return;
    setState(() {
      _isEditing = false;
      _hasAttemptedSubmit = false;
      _hardErrorBanner = null;
    });
  }

  void _selectNormalEnvironment() {
    setState(() {
      _isRaining = false;
      _isHeavyTraffic = false;
      _isHilly = false;
      _hasAuxLoad = false;
    });
  }

  Future<void> _capturePhoto({required bool isStart}) async {
    setState(() {
      if (isStart) {
        _isCapturingStartPhoto = true;
      } else {
        _isCapturingEndPhoto = true;
      }
    });

    try {
      final photoService = ref.read(dashboardPhotoServiceProvider);
      final newPath = await photoService.captureAndCompress(
        prefix: isStart ? 'dash_start' : 'dash_end',
      );
      if (!mounted) return;
      if (newPath != null) {
        final previousPath = isStart ? _editStartPhotoPath : _editEndPhotoPath;
        if (previousPath != null && previousPath != newPath) {
          if (_newlyCapturedPaths.contains(previousPath)) {
            await photoService.deletePhoto(previousPath);
            _newlyCapturedPaths.remove(previousPath);
          } else {
            _pathsToDeleteOnSave.add(previousPath);
          }
        }
        _newlyCapturedPaths.add(newPath);
        setState(() {
          if (isStart) {
            _editStartPhotoPath = newPath;
          } else {
            _editEndPhotoPath = newPath;
          }
        });
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ไม่สามารถถ่ายรูปหน้าปัดได้: $error')),
      );
    } finally {
      if (mounted) {
        setState(() {
          if (isStart) {
            _isCapturingStartPhoto = false;
          } else {
            _isCapturingEndPhoto = false;
          }
        });
      }
    }
  }

  Future<void> _removePhoto({required bool isStart}) async {
    final currentPath = isStart ? _editStartPhotoPath : _editEndPhotoPath;
    if (currentPath != null) {
      if (_newlyCapturedPaths.contains(currentPath)) {
        await ref.read(dashboardPhotoServiceProvider).deletePhoto(currentPath);
        _newlyCapturedPaths.remove(currentPath);
      } else {
        _pathsToDeleteOnSave.add(currentPath);
      }
    }
    if (!mounted) return;
    setState(() {
      if (isStart) {
        _editStartPhotoPath = null;
      } else {
        _editEndPhotoPath = null;
      }
    });
  }

  TripEvaluation? _computeEditEvaluation(TripDetailContext data) {
    final startSoc = TripValidators.parseNumber(_startSocController.text);
    final endSoc = TripValidators.parseNumber(_endSocController.text);
    final startOdo = TripValidators.parseNumber(_startOdoController.text);
    final endOdo = TripValidators.parseNumber(_endOdoController.text);
    if (startSoc == null ||
        endSoc == null ||
        startOdo == null ||
        endOdo == null) {
      return null;
    }
    if (startSoc < 0 || startSoc > 100 || endSoc < 0 || endSoc > 100) {
      return null;
    }
    if (startOdo <= 0 || endOdo <= startOdo) return null;

    final effectivePointCount = data.stats.pointCount > 0
        ? data.stats.pointCount
        : data.trip.pointCount;

    return TripValidators.evaluateEndTrip(
      startSoc: startSoc,
      endSoc: endSoc,
      startOdoKm: startOdo,
      endOdoKm: endOdo,
      batteryKwh: data.vehicle.batteryKwh,
      pointCount: effectivePointCount,
      noFixCount: data.stats.noFixCount,
      hasGpsGapOver60Sec: data.stats.hasGpsGapOver60Sec,
      gpsDistanceKm: data.trip.gpsDistanceKm ?? 0.0,
    );
  }

  Future<void> _saveEdits(
    TripDetailContext data, {
    required bool allowChargedMidTrip,
  }) async {
    FocusScope.of(context).unfocus();
    if (!_hasAttemptedSubmit) {
      setState(() => _hasAttemptedSubmit = true);
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final startSoc = TripValidators.parseNumber(_startSocController.text)!;
    final endSoc = TripValidators.parseNumber(_endSocController.text)!;
    final startOdo = TripValidators.parseNumber(_startOdoController.text)!;
    final endOdo = TripValidators.parseNumber(_endOdoController.text)!;
    final dashKwh = TripValidators.parseNumber(_dashKwhController.text);

    final effectivePointCount = data.stats.pointCount > 0
        ? data.stats.pointCount
        : data.trip.pointCount;

    final evaluation = TripValidators.evaluateEndTrip(
      startSoc: startSoc,
      endSoc: endSoc,
      startOdoKm: startOdo,
      endOdoKm: endOdo,
      batteryKwh: data.vehicle.batteryKwh,
      pointCount: effectivePointCount,
      noFixCount: data.stats.noFixCount,
      hasGpsGapOver60Sec: data.stats.hasGpsGapOver60Sec,
      gpsDistanceKm: data.trip.gpsDistanceKm ?? 0.0,
    );

    if (evaluation.isChargedMidTrip && !allowChargedMidTrip) {
      setState(() {
        _hardErrorBanner =
            '% แบตปลายทาง (${NumberFormatUtils.formatSoc(endSoc)}) มากกว่าตอนเริ่ม '
            '(${NumberFormatUtils.formatSoc(startSoc)}) กรุณาตรวจสอบตัวเลข '
            'หรือเลือกปุ่ม "บันทึกเป็นทริปมีชาร์จแทรก (CHARGED_MID_TRIP)" ด้านล่าง';
      });
      return;
    }

    if (evaluation.requiresSoftWarningDialog) {
      final proceed = await showTripAnomalyWarningDialog(
        context,
        evaluation: evaluation,
      );
      if (!proceed || !mounted) return;
    }

    setState(() {
      _isSaving = true;
      _hardErrorBanner = null;
    });

    try {
      final notes = _notesController.text.trim();
      final edited = data.trip.copyWith(
        startSoc: startSoc,
        endSoc: endSoc,
        startOdoKm: startOdo,
        endOdoKm: endOdo,
        odoDistanceKm: evaluation.odoDistanceKm,
        dashKwh100km: dashKwh,
        calcKwh100km: evaluation.calcKwh100km,
        driveMode: _driveMode,
        acSetting: _acSetting,
        passengers: _passengers,
        isRaining: _isRaining,
        isHeavyTraffic: _isHeavyTraffic,
        isHilly: _isHilly,
        hasAuxLoad: _hasAuxLoad,
        notes: notes.isEmpty ? null : notes,
        startPhotoPath: _editStartPhotoPath,
        endPhotoPath: _editEndPhotoPath,
        qualityFlag: evaluation.qualityFlag,
      );

      final wasExported = data.trip.isExported;
      await ref.read(tripRepositoryProvider).updateEditedTrip(edited);

      final photoService = ref.read(dashboardPhotoServiceProvider);
      for (final oldPath in _pathsToDeleteOnSave) {
        await photoService.deletePhoto(oldPath);
      }
      _pathsToDeleteOnSave.clear();
      _newlyCapturedPaths.clear();

      ref.invalidate(tripDetailContextProvider(widget.tripId));
      ref.invalidate(latestOdometerProvider(data.trip.vehicleId));
      await ref.read(tripHistoryProvider.notifier).load();

      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _isEditing = false;
        _hasAttemptedSubmit = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            wasExported
                ? 'บันทึกการแก้ไขแล้ว (${evaluation.qualityFlag}) • รีเซ็ตสถานะเป็นรอส่งออกใหม่'
                : 'บันทึกการแก้ไขเรียบร้อยแล้ว (${evaluation.qualityFlag})',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _hardErrorBanner = 'ไม่สามารถบันทึกการแก้ไขได้: $error';
      });
    }
  }

  Future<void> _exportSingleTrip(Trip trip) async {
    final result = await showExportOptionsSheet(context, trips: [trip]);
    if (!mounted || result == null) return;

    ref.invalidate(tripDetailContextProvider(widget.tripId));
    await ref.read(tripHistoryProvider.notifier).load();

    if (!mounted) return;
    final message = result.wasMarkedExported
        ? 'ส่งออกไฟล์ .zip ของทริปนี้เรียบร้อยแล้ว'
        : 'สร้างไฟล์ .zip แล้ว (ยกเลิกการแชร์)';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(tripDetailContextProvider(widget.tripId));
    final currentData = detailAsync.valueOrNull;

    return ResponsiveScaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'แก้ไขข้อมูลทริป' : 'รายละเอียดทริป'),
        actions: [
          if (!_isEditing && currentData != null) ...[
            if (currentData.trip.status == 'COMPLETED')
              IconButton(
                key: const ValueKey('detail_export_icon_button'),
                tooltip: 'ส่งออกทริปนี้ (.zip)',
                onPressed: () => _exportSingleTrip(currentData.trip),
                icon: const Icon(Icons.ios_share_rounded),
              ),
            TextButton.icon(
              key: const ValueKey('detail_edit_button'),
              onPressed: () => _enterEditMode(currentData.trip),
              icon: const Icon(Icons.edit_outlined, size: 19),
              label: const Text('แก้ไข'),
            ),
          ] else if (_isEditing)
            TextButton(
              key: const ValueKey('detail_cancel_edit_button'),
              onPressed: _isSaving ? null : _cancelEditMode,
              child: const Text('ยกเลิก'),
            ),
        ],
      ),
      body: detailAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Card(
          color: AppColors.dangerSurface,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'ไม่สามารถโหลดรายละเอียดทริปได้: $error',
              style: const TextStyle(color: AppColors.danger),
            ),
          ),
        ),
        data: (data) {
          if (data == null) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('ไม่พบข้อมูลทริปนี้ในฐานข้อมูล'),
              ),
            );
          }

          if (_isEditing) {
            return _buildEditForm(context, data);
          }
          return _buildViewMode(context, data);
        },
      ),
    );
  }

  Widget _buildViewMode(BuildContext context, TripDetailContext data) {
    final trip = data.trip;
    final stats = data.stats;
    final durationText = RecordingHudScreen.formatDuration(
      trip.durationSec ?? 0,
    );
    final deltaSoc = trip.deltaSoc;
    final deltaSocText = deltaSoc == null
        ? '—'
        : deltaSoc >= 0
            ? '-${NumberFormatUtils.formatSoc(deltaSoc)}'
            : '+${NumberFormatUtils.formatSoc(deltaSoc.abs())}';

    final calcText = trip.calcKwh100km != null
        ? '${NumberFormatUtils.formatCompact(trip.calcKwh100km!, maxDecimals: 2)} kWh/100km'
        : (trip.qualityFlags.contains('CHARGED_MID_TRIP')
            ? 'NULL (ชาร์จกลางทริป)'
            : '—');
    final dashText = trip.dashKwh100km != null
        ? '${NumberFormatUtils.formatCompact(trip.dashKwh100km!, maxDecimals: 2)} kWh/100km'
        : 'ไม่ได้กรอก';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatLocalDateTime(trip.startTimeUtc, trip.timezoneOffsetMin),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'ผู้ขับ: ${data.driverLabel} (${trip.driverId}) • ${data.vehicle.displayLabel}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (trip.status == 'ABORTED')
                      const StatusBadge(
                        label: 'ABORTED',
                        tone: StatusTone.danger,
                      )
                    else ...[
                      for (final flag in trip.qualityFlags)
                        StatusBadge(
                          label: flag,
                          tone: _qualityTone(flag),
                        ),
                      if (trip.isExported)
                        StatusBadge(
                          label: trip.exportedAtUtc != null
                              ? 'ส่งออกแล้ว • ${_formatLocalDateTime(trip.exportedAtUtc!, trip.timezoneOffsetMin)}'
                              : 'ส่งออกแล้ว',
                          tone: StatusTone.info,
                          icon: Icons.check_circle_outline_rounded,
                        )
                      else
                        const StatusBadge(
                          label: 'ยังไม่ส่งออก',
                          tone: StatusTone.warning,
                        ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ค่าหน้าปัดและพลังงาน',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                _DetailRow(
                  label: '% แบตเริ่ม → ปลายทาง',
                  value:
                      '${NumberFormatUtils.formatSoc(trip.startSoc)} → '
                      '${trip.endSoc != null ? NumberFormatUtils.formatSoc(trip.endSoc!) : '—'} ($deltaSocText)',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'เลขไมล์เริ่ม → ปลายทาง',
                  value:
                      '${NumberFormatUtils.formatOdo(trip.startOdoKm)} → '
                      '${trip.endOdoKm != null ? NumberFormatUtils.formatOdo(trip.endOdoKm!) : '—'}',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'ระยะทางจากเลขไมล์',
                  value: trip.odoDistanceKm != null
                      ? NumberFormatUtils.formatOdo(trip.odoDistanceKm!)
                      : '—',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'ระยะทางจาก GPS (เทียบเช็ก)',
                  value: trip.gpsDistanceKm != null
                      ? '${NumberFormatUtils.formatCompact(trip.gpsDistanceKm!, maxDecimals: 2)} กม.'
                      : '—',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'อัตราสิ้นเปลืองคำนวณ',
                  value: calcText,
                  highlight: true,
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'อัตราสิ้นเปลืองหน้าจอรถ',
                  value: dashText,
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'ระยะเวลาบันทึก',
                  value: durationText,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'บริบทการขับขี่',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                _DetailRow(
                  label: 'โหมดขับขี่',
                  value: _driveModeLabel(trip.driveMode),
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'ระบบปรับอากาศ (แอร์)',
                  value: _acSettingLabel(trip.acSetting),
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'จำนวนผู้โดยสาร',
                  value: trip.passengers != null
                      ? (trip.passengers! >= 5
                          ? '5+ คน'
                          : '${trip.passengers} คน')
                      : '—',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'สภาพแวดล้อม',
                  value: _environmentSummary(trip),
                ),
                if (trip.notes != null && trip.notes!.trim().isNotEmpty) ...[
                  const Divider(height: 20),
                  _DetailRow(
                    label: 'หมายเหตุ',
                    value: trip.notes!.trim(),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'สถิติ GPS และเซ็นเซอร์',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                _DetailRow(
                  label: 'จุดข้อมูล 1 Hz ทั้งหมด',
                  value:
                      '${NumberFormat('#,##0').format(stats.pointCount)} จุด',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'คุณภาพสัญญาณ GPS',
                  value:
                      'OK ${stats.okCount} • คลาดเคลื่อน ${stats.lowAccuracyCount} • NO_FIX ${stats.noFixCount}',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'GPS ขาดหายเกิน 60 วินาที',
                  value: stats.hasGpsGapOver60Sec ? 'พบช่วงขาดหาย' : 'ปกติ',
                ),
                const Divider(height: 20),
                _DetailRow(
                  label: 'UserAccelerometer (RMS)',
                  value: stats.hasAccelerometerData
                      ? 'มีข้อมูล (${NumberFormat('#,##0').format(stats.accelAvailableCount)} จุด)'
                      : 'ไม่มีข้อมูล (Fallback NULL)',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'รูปถ่ายหน้าปัดรถ',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                const Text(
                  'แตะที่รูปเพื่อขยายเต็มจอและซูมตรวจสอบตัวเลข',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact =
                        AppBreakpoints.isCompact(constraints.maxWidth);
                    final startThumb = _PhotoPreviewTile(
                      key: const ValueKey('detail_start_photo_tile'),
                      title: 'หน้าปัดเริ่มต้น',
                      caption:
                          '${NumberFormatUtils.formatSoc(trip.startSoc)} • '
                          '${NumberFormatUtils.formatOdo(trip.startOdoKm)}',
                      photoPath: trip.startPhotoPath,
                    );
                    final endThumb = _PhotoPreviewTile(
                      key: const ValueKey('detail_end_photo_tile'),
                      title: 'หน้าปัดปลายทาง',
                      caption:
                          '${trip.endSoc != null ? NumberFormatUtils.formatSoc(trip.endSoc!) : '—'} • '
                          '${trip.endOdoKm != null ? NumberFormatUtils.formatOdo(trip.endOdoKm!) : '—'}',
                      photoPath: trip.endPhotoPath,
                    );

                    if (isCompact) {
                      return Column(
                        children: [
                          startThumb,
                          const SizedBox(height: 12),
                          endThumb,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: startThumb),
                        const SizedBox(width: 12),
                        Expanded(child: endThumb),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        if (trip.status == 'COMPLETED') ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('detail_export_zip_button'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.secondary,
              minimumSize: const Size(0, 54),
            ),
            onPressed: () => _exportSingleTrip(trip),
            icon: const Icon(Icons.folder_zip_outlined),
            label: const Text('ส่งออกทริปนี้ (.zip)'),
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('detail_bottom_edit_button'),
          onPressed: () => _enterEditMode(trip),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('แก้ไขค่าหน้าปัดและบริบททริป'),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildEditForm(BuildContext context, TripDetailContext data) {
    final liveEval = _computeEditEvaluation(data);
    final isChargedMidTrip = liveEval?.isChargedMidTrip ?? false;

    return Form(
      key: _formKey,
      autovalidateMode: _hasAttemptedSubmit
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.trip.isExported) ...[
            Card(
              color: AppColors.warningSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.warning),
              ),
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: AppColors.warning),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'ทริปนี้เคยส่งออกแล้ว หากบันทึกการแก้ไข ระบบจะรีเซ็ตสถานะเป็น "ยังไม่ส่งออก" เพื่อให้คุณส่งไฟล์ใหม่ได้',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'แก้ไขค่าหน้าปัดเริ่ม–จบ',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact =
                          AppBreakpoints.isCompact(constraints.maxWidth);
                      final startSocField = TextFormField(
                        key: const ValueKey('edit_start_soc_field'),
                        controller: _startSocController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          labelText: '% แบตเริ่มต้น *',
                          prefixIcon: Icon(
                            Icons.battery_charging_full_rounded,
                            color: AppColors.primary,
                          ),
                          suffixText: '%',
                        ),
                        validator: (value) => TripValidators.validateSoc(
                          value,
                          fieldLabel: '% แบตเริ่มต้น',
                        ),
                      );
                      final endSocField = TextFormField(
                        key: const ValueKey('edit_end_soc_field'),
                        controller: _endSocController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          labelText: '% แบตปลายทาง *',
                          prefixIcon: Icon(
                            Icons.battery_std_rounded,
                            color: AppColors.primary,
                          ),
                          suffixText: '%',
                        ),
                        validator: (value) => TripValidators.validateSoc(
                          value,
                          fieldLabel: '% แบตปลายทาง',
                        ),
                      );

                      if (isCompact) {
                        return Column(
                          children: [
                            startSocField,
                            const SizedBox(height: 12),
                            endSocField,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: startSocField),
                          const SizedBox(width: 12),
                          Expanded(child: endSocField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact =
                          AppBreakpoints.isCompact(constraints.maxWidth);
                      final startOdoField = TextFormField(
                        key: const ValueKey('edit_start_odo_field'),
                        controller: _startOdoController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          labelText: 'เลขไมล์เริ่มต้น *',
                          prefixIcon: Icon(
                            Icons.speed_rounded,
                            color: AppColors.secondary,
                          ),
                          suffixText: 'กม.',
                        ),
                        validator: TripValidators.validateStartOdometer,
                      );
                      final endOdoField = TextFormField(
                        key: const ValueKey('edit_end_odo_field'),
                        controller: _endOdoController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          labelText: 'เลขไมล์ปลายทาง *',
                          prefixIcon: Icon(
                            Icons.speed_rounded,
                            color: AppColors.secondary,
                          ),
                          suffixText: 'กม.',
                        ),
                        validator: (value) {
                          final startOdo = TripValidators.parseNumber(
                                _startOdoController.text,
                              ) ??
                              data.trip.startOdoKm;
                          return TripValidators.validateEndOdometer(
                            value,
                            startOdoKm: startOdo,
                          );
                        },
                      );

                      if (isCompact) {
                        return Column(
                          children: [
                            startOdoField,
                            const SizedBox(height: 12),
                            endOdoField,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: startOdoField),
                          const SizedBox(width: 12),
                          Expanded(child: endOdoField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('edit_dash_kwh_field'),
                    controller: _dashKwhController,
                    enabled: !_isSaving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    decoration: const InputDecoration(
                      labelText: 'อัตราสิ้นเปลืองหน้าจอรถ (ไม่บังคับ)',
                      hintText: 'เช่น 13.8',
                      prefixIcon: Icon(
                        Icons.electric_bolt_rounded,
                        color: AppColors.warning,
                      ),
                      suffixText: 'kWh/100km',
                    ),
                    validator: TripValidators.validateDashKwh100km,
                  ),
                ],
              ),
            ),
          ),
          if (liveEval != null) ...[
            const SizedBox(height: 12),
            _EditEvaluationPreviewCard(evaluation: liveEval),
          ],
          if (_hardErrorBanner != null) ...[
            const SizedBox(height: 12),
            Card(
              color: AppColors.dangerSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.danger),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  _hardErrorBanner!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'บริบทการขับขี่ (1-Tap Chips)',
                      maxLines: 1,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'โหมดขับขี่',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_drive_ECO'),
                          label: 'Eco',
                          selected: _driveMode == 'ECO',
                          selectedBg: AppColors.primarySurface,
                          selectedFg: AppColors.primary,
                          selectedBorder: AppColors.primary,
                          onTap: () => setState(() => _driveMode = 'ECO'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_drive_NORMAL'),
                          label: 'Normal',
                          selected: _driveMode == 'NORMAL',
                          selectedBg: AppColors.secondarySurface,
                          selectedFg: AppColors.secondary,
                          selectedBorder: AppColors.secondary,
                          onTap: () => setState(() => _driveMode = 'NORMAL'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_drive_SPORT'),
                          label: 'Sport',
                          selected: _driveMode == 'SPORT',
                          selectedBg: AppColors.dangerSurface,
                          selectedFg: AppColors.danger,
                          selectedBorder: AppColors.danger,
                          onTap: () => setState(() => _driveMode = 'SPORT'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'ระบบปรับอากาศ (แอร์)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_ac_OFF'),
                          label: 'ปิดแอร์',
                          selected: _acSetting == 'OFF',
                          onTap: () => setState(() => _acSetting = 'OFF'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_ac_COLD'),
                          label: 'เย็นจัด (<22°C)',
                          selected: _acSetting == 'COLD',
                          onTap: () => setState(() => _acSetting = 'COLD'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_ac_NORMAL'),
                          label: 'ปกติ (22–24°C)',
                          selected: _acSetting == 'NORMAL',
                          onTap: () => setState(() => _acSetting = 'NORMAL'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StableChipTile(
                          key: const ValueKey('edit_chip_ac_ECO'),
                          label: 'ประหยัด (25°C+)',
                          selected: _acSetting == 'ECO',
                          onTap: () => setState(() => _acSetting = 'ECO'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'จำนวนผู้โดยสาร (รวมคนขับ)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var i = 0; i < 5; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: StableChipTile(
                            key: ValueKey('edit_chip_pax_${i + 1}'),
                            label: i == 4 ? '5+' : '${i + 1}',
                            selected: _passengers == i + 1,
                            compactHorizontalPadding: true,
                            onTap: () => setState(() => _passengers = i + 1),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'สภาพแวดล้อม (เลือกได้หลายข้อ)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StableChipTile(
                        key: const ValueKey('edit_chip_env_NORMAL'),
                        label: 'ปกติ',
                        selected: _isNormalEnvironment,
                        expandWidth: false,
                        onTap: _selectNormalEnvironment,
                      ),
                      StableChipTile(
                        key: const ValueKey('edit_chip_env_RAIN'),
                        label: 'ฝนตก',
                        selected: _isRaining,
                        expandWidth: false,
                        onTap: () => setState(() => _isRaining = !_isRaining),
                      ),
                      StableChipTile(
                        key: const ValueKey('edit_chip_env_TRAFFIC'),
                        label: 'รถติดหนัก',
                        selected: _isHeavyTraffic,
                        expandWidth: false,
                        onTap: () => setState(
                          () => _isHeavyTraffic = !_isHeavyTraffic,
                        ),
                      ),
                      StableChipTile(
                        key: const ValueKey('edit_chip_env_HILLY'),
                        label: 'ขึ้นเขา/สะพานชัน',
                        selected: _isHilly,
                        expandWidth: false,
                        onTap: () => setState(() => _isHilly = !_isHilly),
                      ),
                      StableChipTile(
                        key: const ValueKey('edit_chip_env_AUX'),
                        label: 'เปิดโหลดไฟเสริม',
                        selected: _hasAuxLoad,
                        expandWidth: false,
                        onTap: () => setState(() => _hasAuxLoad = !_hasAuxLoad),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const ValueKey('edit_notes_field'),
                    controller: _notesController,
                    enabled: !_isSaving,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'หมายเหตุสั้นๆ (ไม่บังคับ)',
                      hintText: 'เช่น ขึ้นทางด่วนโทลล์เวย์ ลมแรง',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'รูปถ่ายหน้าปัดรถ',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  DashboardPhotoCard(
                    title: 'รูปถ่ายหน้าปัดเริ่มต้น (Optional)',
                    photoPath: _editStartPhotoPath,
                    isCapturing: _isCapturingStartPhoto,
                    onCapture: () => _capturePhoto(isStart: true),
                    onRemove: () => _removePhoto(isStart: true),
                  ),
                  const SizedBox(height: 12),
                  DashboardPhotoCard(
                    title: 'รูปถ่ายหน้าปัดปลายทาง (Optional)',
                    photoPath: _editEndPhotoPath,
                    isCapturing: _isCapturingEndPhoto,
                    onCapture: () => _capturePhoto(isStart: false),
                    onRemove: () => _removePhoto(isStart: false),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (isChargedMidTrip) ...[
            Card(
              color: AppColors.warningSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.warning, width: 1.5),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'ตรวจพบ % แบตปลายทางมากกว่าตอนเริ่มทริป',
                      style: TextStyle(
                        color: AppColors.warning,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'ระบบจะบันทึก calc_kwh_100km เป็น NULL และติดป้าย CHARGED_MID_TRIP',
                      style: TextStyle(color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('edit_save_charged_mid_trip_button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.warning,
                      ),
                      onPressed: _isSaving
                          ? null
                          : () => _saveEdits(data, allowChargedMidTrip: true),
                      icon: const Icon(Icons.ev_station_rounded),
                      label: const Text(
                        'บันทึกเป็นทริปมีชาร์จแทรก (CHARGED_MID_TRIP)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            FilledButton.icon(
              key: const ValueKey('edit_save_changes_button'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 56),
              ),
              onPressed: _isSaving
                  ? null
                  : () => _saveEdits(data, allowChargedMidTrip: false),
              icon: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _isSaving ? 'กำลังบันทึกการแก้ไข...' : 'บันทึกการแก้ไข',
              ),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _isSaving ? null : _cancelEditMode,
            child: const Text('ยกเลิกการแก้ไข'),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 14,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
              color: highlight ? AppColors.primary : AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _PhotoPreviewTile extends StatelessWidget {
  const _PhotoPreviewTile({
    super.key,
    required this.title,
    required this.caption,
    required this.photoPath,
  });

  final String title;
  final String caption;
  final String? photoPath;

  @override
  Widget build(BuildContext context) {
    final hasPath = photoPath != null && photoPath!.isNotEmpty;
    final file = hasPath ? File(photoPath!) : null;
    final exists = file != null && file.existsSync();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          if (hasPath)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => showDashboardPhotoViewer(
                context,
                title: title,
                photoPath: photoPath!,
                subtitle: caption,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: exists
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.file(
                              file,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  _missingPhotoBox('ไม่สามารถแสดงรูปได้'),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.zoom_in_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'ซูมดู',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : _missingPhotoBox('แตะเพื่อดู (ไม่พบไฟล์ในเครื่อง)'),
                ),
              ),
            )
          else
            AspectRatio(
              aspectRatio: 16 / 9,
              child: _missingPhotoBox('ไม่ได้ถ่ายรูป'),
            ),
        ],
      ),
    );
  }

  Widget _missingPhotoBox(String text) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.photo_outlined,
            color: AppColors.textSecondary,
            size: 24,
          ),
          const SizedBox(height: 4),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _EditEvaluationPreviewCard extends StatelessWidget {
  const _EditEvaluationPreviewCard({required this.evaluation});

  final TripEvaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final isValid = evaluation.qualityFlag == 'VALID';
    return Card(
      color: isValid ? AppColors.primarySurface : AppColors.warningSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isValid ? AppColors.primary : AppColors.warning,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'ผลคำนวณใหม่',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (evaluation.qualityFlags.isEmpty)
                  const StatusBadge(
                    label: 'VALID',
                    tone: StatusTone.success,
                  )
                else
                  for (final flag in evaluation.qualityFlags)
                    StatusBadge(
                      label: flag,
                      tone: _qualityTone(flag),
                    ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'ระยะทางไมล์: ${NumberFormatUtils.formatOdo(evaluation.odoDistanceKm)} • '
              'ΔSoC: ${NumberFormatUtils.formatSoc(evaluation.deltaSoc)} • '
              'คำนวณได้: ${evaluation.calcKwh100km != null ? '${NumberFormatUtils.formatCompact(evaluation.calcKwh100km!, maxDecimals: 2)} kWh/100km' : 'NULL'}',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

StatusTone _qualityTone(String flag) {
  return switch (flag) {
    'VALID' => StatusTone.success,
    'CHARGED_MID_TRIP' => StatusTone.danger,
    'ODO_GPS_MISMATCH' ||
    'LOW_GPS_POINTS' ||
    'SHORT_TRIP' ||
    'GPS_GAP' =>
      StatusTone.warning,
    _ => StatusTone.neutral,
  };
}

String _formatLocalDateTime(String utcIso, int timezoneOffsetMin) {
  final utc = DateTime.tryParse(utcIso)?.toUtc();
  if (utc == null) return utcIso;
  final local = utc.add(Duration(minutes: timezoneOffsetMin));
  return DateFormat('dd/MM/yyyy • HH:mm').format(local);
}

String _driveModeLabel(String? mode) => switch (mode) {
      'ECO' => 'Eco',
      'NORMAL' => 'Normal',
      'SPORT' => 'Sport',
      _ => '—',
    };

String _acSettingLabel(String? ac) => switch (ac) {
      'OFF' => 'ปิดแอร์',
      'COLD' => 'เย็นจัด (<22°C)',
      'NORMAL' => 'ปกติ (22–24°C)',
      'ECO' => 'ประหยัด (25°C+)',
      _ => '—',
    };

String _environmentSummary(Trip trip) {
  final tags = <String>[
    if (trip.isRaining) 'ฝนตก',
    if (trip.isHeavyTraffic) 'รถติดหนัก',
    if (trip.isHilly) 'ขึ้นเขา/สะพานชัน',
    if (trip.hasAuxLoad) 'เปิดโหลดไฟเสริม',
  ];
  return tags.isEmpty ? 'ปกติ' : tags.join(' • ');
}
