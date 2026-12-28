import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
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
import 'package:evsense/core/widgets/status_badge.dart';
import 'package:evsense/features/trip_logger/application/end_trip_preferences_service.dart';
import 'package:evsense/features/trip_logger/presentation/home_pre_trip_screen.dart';
import 'package:evsense/features/trip_logger/presentation/recording_hud_screen.dart';

class EndTripContext {
  const EndTripContext({
    required this.trip,
    required this.vehicle,
    required this.driverDisplayName,
    required this.summary,
    required this.hasGpsGapOver60Sec,
  });

  final Trip trip;
  final Vehicle vehicle;
  final String driverDisplayName;
  final TripTelemetrySummary summary;
  final bool hasGpsGapOver60Sec;
}

final endTripContextProvider = FutureProvider.autoDispose
    .family<EndTripContext?, String>((ref, tripId) async {
      final tripRepo = ref.watch(tripRepositoryProvider);
      final vehicleRepo = ref.watch(vehicleRepositoryProvider);
      final driverRepo = ref.watch(driverRepositoryProvider);
      final telemetryRepo = ref.watch(telemetryRepositoryProvider);

      final trip = await tripRepo.getById(tripId);
      if (trip == null) return null;

      final vehicle =
          await vehicleRepo.getById(trip.vehicleId) ??
          DefaultSeedData.omodaC5Ev2026MaxPlus;
      final driver = await driverRepo.getById(trip.driverId);
      final summary = await telemetryRepo.getSummary(tripId);
      final hasGap = await telemetryRepo.hasGpsGapOverSeconds(tripId);

      return EndTripContext(
        trip: trip,
        vehicle: vehicle,
        driverDisplayName: driver?.uiLabel ?? trip.driverId,
        summary: summary,
        hasGpsGapOver60Sec: hasGap,
      );
    });

class EndTripScreen extends ConsumerStatefulWidget {
  const EndTripScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<EndTripScreen> createState() => _EndTripScreenState();
}

class _EndTripScreenState extends ConsumerState<EndTripScreen> {
  final _formKey = GlobalKey<FormState>();
  final _endSocController = TextEditingController();
  final _endOdoController = TextEditingController();
  final _dashKwhController = TextEditingController();
  final _notesController = TextEditingController();

  String _driveMode = EndTripChipPrefs.defaultDriveMode;
  String _acSetting = EndTripChipPrefs.defaultAcSetting;
  int _passengers = EndTripChipPrefs.defaultPassengers;
  bool _isRaining = false;
  bool _isHeavyTraffic = false;
  bool _isHilly = false;
  bool _hasAuxLoad = false;

  String? _endPhotoPath;
  bool _isCapturingPhoto = false;
  bool _isSaving = false;
  bool _hasAttemptedSubmit = false;
  String? _hardErrorBanner;

  bool get _isNormalEnvironment =>
      !_isRaining && !_isHeavyTraffic && !_isHilly && !_hasAuxLoad;

  @override
  void initState() {
    super.initState();
    _endSocController.addListener(_onFieldChanged);
    _endOdoController.addListener(_onFieldChanged);
    Future.microtask(_loadSavedChipPrefs);
  }

  Future<void> _loadSavedChipPrefs() async {
    final prefs = await ref.read(endTripPreferencesServiceProvider).load();
    if (!mounted) return;
    setState(() {
      _driveMode = prefs.driveMode;
      _acSetting = prefs.acSetting;
      _passengers = prefs.passengers;
    });
  }

  void _onFieldChanged() {
    if (!mounted) return;
    setState(() {
      _hardErrorBanner = null;
    });
    if (_hasAttemptedSubmit) {
      _formKey.currentState?.validate();
    }
  }

  void _selectNormalEnvironment() {
    setState(() {
      _isRaining = false;
      _isHeavyTraffic = false;
      _isHilly = false;
      _hasAuxLoad = false;
    });
  }

  @override
  void dispose() {
    _endSocController.removeListener(_onFieldChanged);
    _endOdoController.removeListener(_onFieldChanged);
    _endSocController.dispose();
    _endOdoController.dispose();
    _dashKwhController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _captureEndPhoto() async {
    setState(() => _isCapturingPhoto = true);
    try {
      final photoService = ref.read(dashboardPhotoServiceProvider);
      final previousPath = _endPhotoPath;
      final path = await photoService.captureAndCompress(prefix: 'dash_end');
      if (!mounted) return;
      if (path != null) {
        if (previousPath != null && previousPath != path) {
          await photoService.deletePhoto(previousPath);
        }
        setState(() => _endPhotoPath = path);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ไม่สามารถถ่ายรูปหน้าปัดได้: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _isCapturingPhoto = false);
      }
    }
  }

  Future<void> _removeEndPhoto() async {
    final path = _endPhotoPath;
    setState(() => _endPhotoPath = null);
    await ref.read(dashboardPhotoServiceProvider).deletePhoto(path);
  }

  TripEvaluation? _computeLiveEvaluation(EndTripContext data) {
    final endSoc = TripValidators.parseNumber(_endSocController.text);
    final endOdo = TripValidators.parseNumber(_endOdoController.text);
    if (endSoc == null || endOdo == null) return null;
    if (endSoc < 0 || endSoc > 100) return null;
    if (endOdo <= data.trip.startOdoKm) return null;

    final effectivePointCount = data.summary.pointCount > 0
        ? data.summary.pointCount
        : data.trip.pointCount;

    return TripValidators.evaluateEndTrip(
      startSoc: data.trip.startSoc,
      endSoc: endSoc,
      startOdoKm: data.trip.startOdoKm,
      endOdoKm: endOdo,
      batteryKwh: data.vehicle.batteryKwh,
      pointCount: effectivePointCount,
      noFixCount: data.summary.noFixCount,
      hasGpsGapOver60Sec: data.hasGpsGapOver60Sec,
      gpsDistanceKm: data.trip.gpsDistanceKm ?? 0.0,
    );
  }

  Future<void> _saveTrip(
    EndTripContext data, {
    required bool allowChargedMidTrip,
  }) async {
    FocusScope.of(context).unfocus();
    if (!_hasAttemptedSubmit) {
      setState(() => _hasAttemptedSubmit = true);
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final endSoc = TripValidators.parseNumber(_endSocController.text)!;
    final endOdo = TripValidators.parseNumber(_endOdoController.text)!;
    final dashKwh = TripValidators.parseNumber(_dashKwhController.text);

    final effectivePointCount = data.summary.pointCount > 0
        ? data.summary.pointCount
        : data.trip.pointCount;

    final evaluation = TripValidators.evaluateEndTrip(
      startSoc: data.trip.startSoc,
      endSoc: endSoc,
      startOdoKm: data.trip.startOdoKm,
      endOdoKm: endOdo,
      batteryKwh: data.vehicle.batteryKwh,
      pointCount: effectivePointCount,
      noFixCount: data.summary.noFixCount,
      hasGpsGapOver60Sec: data.hasGpsGapOver60Sec,
      gpsDistanceKm: data.trip.gpsDistanceKm ?? 0.0,
    );

    if (evaluation.isChargedMidTrip && !allowChargedMidTrip) {
      setState(() {
        _hardErrorBanner =
            '% แบตปลายทาง (${NumberFormatUtils.formatSoc(endSoc)}) มากกว่าตอนเริ่ม (${NumberFormatUtils.formatSoc(data.trip.startSoc)}) '
            'กรุณาตรวจสอบตัวเลข หรือเลือกปุ่ม "บันทึกเป็นทริปมีชาร์จแทรก (CHARGED_MID_TRIP)" ด้านล่าง';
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
      final nowUtc = DateTime.now().toUtc().toIso8601String();
      final durationSec = data.summary.lastElapsedSec > 0
          ? data.summary.lastElapsedSec
          : (data.trip.durationSec ?? 0);
      final notes = _notesController.text.trim();

      final updatedTrip = Trip(
        tripId: data.trip.tripId,
        schemaVersion: data.trip.schemaVersion,
        appVersion: data.trip.appVersion,
        deviceModel: data.trip.deviceModel,
        driverId: data.trip.driverId,
        vehicleId: data.trip.vehicleId,
        startTimeUtc: data.trip.startTimeUtc,
        endTimeUtc: nowUtc,
        timezoneOffsetMin: data.trip.timezoneOffsetMin,
        durationSec: durationSec,
        startSoc: data.trip.startSoc,
        endSoc: endSoc,
        startOdoKm: data.trip.startOdoKm,
        endOdoKm: endOdo,
        odoDistanceKm: evaluation.odoDistanceKm,
        gpsDistanceKm: data.trip.gpsDistanceKm,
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
        startPhotoPath: data.trip.startPhotoPath,
        endPhotoPath: _endPhotoPath,
        status: 'COMPLETED',
        qualityFlag: evaluation.qualityFlag,
        pointCount: data.summary.pointCount,
        syncStatus: 'PENDING',
        exportedAtUtc: data.trip.exportedAtUtc,
      );

      await ref.read(tripRepositoryProvider).update(updatedTrip);

      // Remember the driver's latest drive mode, AC, and passengers for the next trip
      // (environment always resets to ปกติ on new trips).
      await ref
          .read(endTripPreferencesServiceProvider)
          .save(
            EndTripChipPrefs(
              driveMode: _driveMode,
              acSetting: _acSetting,
              passengers: _passengers,
            ),
          );
      ref.invalidate(latestOdometerProvider(data.trip.vehicleId));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'บันทึกทริปสำเร็จ (${NumberFormatUtils.formatOdo(evaluation.odoDistanceKm)} • ${evaluation.qualityFlag})',
          ),
        ),
      );
      context.go('/');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _hardErrorBanner = 'ไม่สามารถบันทึกทริปลง SQLite ได้: $error';
      });
    }
  }

  Future<void> _abortTrip(EndTripContext data) async {
    setState(() => _isSaving = true);
    try {
      await ref
          .read(tripRepositoryProvider)
          .markAborted(
            tripId: data.trip.tripId,
            endTimeUtc: DateTime.now().toUtc().toIso8601String(),
            durationSec: data.summary.lastElapsedSec > 0
                ? data.summary.lastElapsedSec
                : (data.trip.durationSec ?? 0),
            gpsDistanceKm: data.trip.gpsDistanceKm ?? 0.0,
            pointCount: data.summary.pointCount,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ยกเลิกทริปและบันทึกสถานะ ABORTED แล้ว')),
      );
      context.go('/');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _hardErrorBanner = 'ไม่สามารถยกเลิกทริปได้: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final contextAsync = ref.watch(endTripContextProvider(widget.tripId));

    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('ปิดทริปและบันทึกค่าหน้าปัด')),
      body: contextAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'ไม่สามารถโหลดข้อมูลทริปได้: $error',
              style: const TextStyle(color: AppColors.danger),
            ),
          ),
        ),
        data: (data) {
          if (data == null) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'ไม่พบข้อมูลทริปที่ต้องการปิด',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () => context.go('/'),
                      child: const Text('กลับหน้าแรก'),
                    ),
                  ],
                ),
              ),
            );
          }

          final liveEval = _computeLiveEvaluation(data);
          final isChargedMidTrip = liveEval?.isChargedMidTrip ?? false;
          final suggestedEndSoc = (data.trip.startSoc - 10).clamp(0.0, 100.0);
          final suggestedEndOdo = data.trip.startOdoKm + 20;

          return Form(
            key: _formKey,
            autovalidateMode: _hasAttemptedSubmit
                ? AutovalidateMode.onUserInteraction
                : AutovalidateMode.disabled,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StartReferenceCard(data: data),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'ค่าหน้าปัดปลายทาง',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Ground Truth',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                key: const ValueKey('end_trip_soc_field'),
                                controller: _endSocController,
                                enabled: !_isSaving,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                textInputAction: TextInputAction.next,
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.,]'),
                                  ),
                                ],
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                                decoration: InputDecoration(
                                  labelText: 'แบต (%)',
                                  hintText:
                                      'เช่น ${NumberFormatUtils.formatPlain(suggestedEndSoc)}',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 12,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.battery_std_rounded,
                                    color: AppColors.primary,
                                    size: 19,
                                  ),
                                  prefixIconConstraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                  ),
                                  suffixText: '%',
                                ),
                                validator: (value) =>
                                    TripValidators.validateSoc(
                                      value,
                                      fieldLabel: '% แบตปลายทาง',
                                    ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                key: const ValueKey('end_trip_odo_field'),
                                controller: _endOdoController,
                                enabled: !_isSaving,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                textInputAction: TextInputAction.next,
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.,]'),
                                  ),
                                ],
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                                decoration: InputDecoration(
                                  labelText: 'เลขไมล์',
                                  hintText: NumberFormatUtils.formatPlain(
                                    suggestedEndOdo,
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 12,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.speed_rounded,
                                    color: AppColors.textSecondary,
                                    size: 19,
                                  ),
                                  prefixIconConstraints: const BoxConstraints(
                                    minWidth: 34,
                                    minHeight: 34,
                                  ),
                                  suffixText: 'กม.',
                                ),
                                validator: (value) =>
                                    TripValidators.validateEndOdometer(
                                      value,
                                      startOdoKm: data.trip.startOdoKm,
                                    ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('end_trip_dash_kwh_field'),
                          controller: _dashKwhController,
                          enabled: !_isSaving,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.,]'),
                            ),
                          ],
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          decoration: const InputDecoration(
                            labelText: 'kWh/100km หน้าปัด',
                            hintText: 'ไม่บังคับ',
                            prefixIcon: Icon(
                              Icons.electric_bolt_rounded,
                              color: AppColors.warning,
                            ),
                            suffixText: 'kWh/100km',
                          ),
                          validator: TripValidators.validateDashKwh100km,
                        ),
                        const SizedBox(height: 12),
                        DashboardPhotoCard(
                          title: 'รูปถ่ายหน้าปัดปลายทาง (ไม่บังคับ)',
                          photoPath: _endPhotoPath,
                          isCapturing: _isCapturingPhoto,
                          compact: true,
                          onCapture: _captureEndPhoto,
                          onRemove: _removeEndPhoto,
                        ),
                      ],
                    ),
                  ),
                ),
                if (liveEval != null) ...[
                  const SizedBox(height: 12),
                  _LiveEvaluationCard(evaluation: liveEval),
                ],
                if (_hardErrorBanner != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: AppColors.dangerSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppColors.cardRadius),
                      side: const BorderSide(color: AppColors.danger),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppColors.danger,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _hardErrorBanner!,
                              style: const TextStyle(
                                color: AppColors.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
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
                        const _ChipSectionLabel('โหมดขับขี่'),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_drive_ECO'),
                                label: 'Eco',
                                selected: _driveMode == 'ECO',
                                onTap: () => setState(() => _driveMode = 'ECO'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_drive_NORMAL'),
                                label: 'Normal',
                                selected: _driveMode == 'NORMAL',
                                onTap: () =>
                                    setState(() => _driveMode = 'NORMAL'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_drive_SPORT'),
                                label: 'Sport',
                                selected: _driveMode == 'SPORT',
                                onTap: () =>
                                    setState(() => _driveMode = 'SPORT'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const _ChipSectionLabel('ระบบปรับอากาศ (แอร์)'),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_ac_OFF'),
                                label: 'ปิดแอร์',
                                selected: _acSetting == 'OFF',
                                onTap: () => setState(() => _acSetting = 'OFF'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_ac_COLD'),
                                label: 'เย็นจัด (<22°C)',
                                selected: _acSetting == 'COLD',
                                onTap: () =>
                                    setState(() => _acSetting = 'COLD'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_ac_NORMAL'),
                                label: 'ปกติ (22–24°C)',
                                selected: _acSetting == 'NORMAL',
                                onTap: () =>
                                    setState(() => _acSetting = 'NORMAL'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_ac_ECO'),
                                label: 'ประหยัด (25°C+)',
                                selected: _acSetting == 'ECO',
                                onTap: () => setState(() => _acSetting = 'ECO'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const _ChipSectionLabel('จำนวนผู้โดยสาร (รวมคนขับ)'),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (var i = 0; i < 5; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              Expanded(
                                child: _StableChipTile(
                                  key: ValueKey('chip_pax_${i + 1}'),
                                  label: i == 4 ? '5+' : '${i + 1}',
                                  selected: _passengers == i + 1,
                                  compactHorizontalPadding: true,
                                  onTap: () =>
                                      setState(() => _passengers = i + 1),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 16),
                        const _ChipSectionLabel(
                          'สภาพแวดล้อม (เลือกได้หลายข้อ)',
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_env_NORMAL'),
                                label: 'ปกติ',
                                selected: _isNormalEnvironment,
                                onTap: _selectNormalEnvironment,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_env_RAIN'),
                                label: 'ฝนตก',
                                selected: _isRaining,
                                onTap: () =>
                                    setState(() => _isRaining = !_isRaining),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_env_TRAFFIC'),
                                label: 'รถติดหนัก',
                                selected: _isHeavyTraffic,
                                onTap: () => setState(
                                  () => _isHeavyTraffic = !_isHeavyTraffic,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_env_HILLY'),
                                label: 'ขึ้นเขา/สะพานชัน',
                                selected: _isHilly,
                                onTap: () =>
                                    setState(() => _isHilly = !_isHilly),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _StableChipTile(
                                key: const ValueKey('chip_env_AUX'),
                                label: 'เปิดโหลดไฟเสริม',
                                selected: _hasAuxLoad,
                                onTap: () =>
                                    setState(() => _hasAuxLoad = !_hasAuxLoad),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(child: SizedBox.shrink()),
                          ],
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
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
                const SizedBox(height: 16),
                if (isChargedMidTrip) ...[
                  Card(
                    color: AppColors.warningSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppColors.cardRadius),
                      side: const BorderSide(
                        color: AppColors.warning,
                        width: 1.5,
                      ),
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
                          Text(
                            'หากมีการแวะชาร์จไฟกลางทริป ระบบจะบันทึก calc_kwh_100km เป็น NULL และติดป้าย CHARGED_MID_TRIP',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            key: const ValueKey('save_charged_mid_trip_button'),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.warning,
                            ),
                            onPressed: _isSaving
                                ? null
                                : () => _saveTrip(
                                    data,
                                    allowChargedMidTrip: true,
                                  ),
                            icon: const Icon(Icons.ev_station_rounded),
                            label: const Text(
                              'บันทึกเป็นทริปมีชาร์จแทรก (CHARGED_MID_TRIP)',
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: const BorderSide(color: AppColors.danger),
                            ),
                            onPressed: _isSaving
                                ? null
                                : () => _abortTrip(data),
                            icon: const Icon(Icons.cancel_outlined),
                            label: const Text('ยกเลิกทริป'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  FilledButton.icon(
                    key: const ValueKey('save_trip_button'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                    ),
                    onPressed: _isSaving
                        ? null
                        : () => _saveTrip(data, allowChargedMidTrip: false),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline_rounded),
                    label: Text(
                      _isSaving ? 'กำลังบันทึกทริป...' : 'บันทึกทริป',
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StartReferenceCard extends StatelessWidget {
  const _StartReferenceCard({required this.data});

  final EndTripContext data;

  @override
  Widget build(BuildContext context) {
    final trip = data.trip;
    final durationSec = data.summary.lastElapsedSec > 0
        ? data.summary.lastElapsedSec
        : (trip.durationSec ?? 0);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ผู้ขับ: ${data.driverDisplayName} • ${data.vehicle.displayLabel}',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'เริ่มต้น: ${NumberFormatUtils.formatSoc(trip.startSoc)} • '
              '${NumberFormatUtils.formatOdo(trip.startOdoKm)}',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 16,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'ระยะ GPS: ${(trip.gpsDistanceKm ?? 0.0).toStringAsFixed(2)} กม. • '
              'เวลา ${RecordingHudScreen.formatDuration(durationSec)} • '
              '${data.summary.pointCount} จุด',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Semantic tinted summary card (distance • ΔSoC • kWh/100).
class _LiveEvaluationCard extends StatelessWidget {
  const _LiveEvaluationCard({required this.evaluation});

  final TripEvaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final kwh = evaluation.calcKwh100km;
    final hasWarning =
        evaluation.qualityFlag != 'VALID' || evaluation.softWarnings.isNotEmpty;
    final bgColor = hasWarning
        ? AppColors.warningSurface
        : AppColors.primarySurface;
    final borderColor = hasWarning
        ? AppColors.warning
        : const Color(0xFF34D399);
    final titleColor = hasWarning
        ? AppColors.textPrimary
        : const Color(0xFF065F46);
    final primaryValueColor = hasWarning
        ? AppColors.textPrimary
        : const Color(0xFF065F46);
    final kwhValueColor = hasWarning
        ? AppColors.textPrimary
        : AppColors.primaryButton;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        border: Border.all(color: borderColor, width: 1.5),
        boxShadow: AppColors.cardShadow,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'สรุปผลคำนวณเบื้องต้น',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: titleColor,
                ),
              ),
              if (evaluation.qualityFlags.isEmpty)
                const StatusBadge(label: 'VALID', tone: StatusTone.success)
              else
                for (final flag in evaluation.qualityFlags)
                  StatusBadge(
                    label: flag,
                    tone: flag == 'CHARGED_MID_TRIP'
                        ? StatusTone.danger
                        : StatusTone.warning,
                  ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _SummaryMetric(
                  label: 'ระยะทาง',
                  value: NumberFormatUtils.formatOdo(evaluation.odoDistanceKm),
                  valueColor: primaryValueColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SummaryMetric(
                  label: 'ΔSoC',
                  value: NumberFormatUtils.formatSoc(evaluation.deltaSoc),
                  valueColor: primaryValueColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SummaryMetric(
                  label: 'kWh/100',
                  value: kwh != null ? kwh.toStringAsFixed(2) : 'NULL',
                  valueColor: kwhValueColor,
                ),
              ),
            ],
          ),
          for (final warning in evaluation.softWarnings) ...[
            const SizedBox(height: 8),
            Text(
              '• $warning',
              style: const TextStyle(
                color: AppColors.warningDark,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _ChipSectionLabel extends StatelessWidget {
  const _ChipSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: Theme.of(context).textTheme.labelLarge);
  }
}

/// Zero-jitter selectable chip tile with identical padding, border width, and
/// fontWeight in both selected and unselected states (no checkmark shift).
class _StableChipTile extends StatelessWidget {
  const _StableChipTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compactHorizontalPadding = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compactHorizontalPadding;

  @override
  Widget build(BuildContext context) {
    final bgColor = selected ? AppColors.primarySurface : AppColors.surface;
    final borderColor = selected ? AppColors.primaryButton : AppColors.border;
    final textColor = selected
        ? AppColors.primaryButton
        : AppColors.textPrimary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: borderColor, width: 1.6),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Container(
              width: double.infinity,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(
                horizontal: compactHorizontalPadding ? 4 : 10,
                vertical: 10,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
