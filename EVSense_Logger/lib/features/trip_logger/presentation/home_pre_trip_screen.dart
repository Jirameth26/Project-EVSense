import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/trip.dart';
import 'package:evsense/core/router/app_router.dart';
import 'package:evsense/core/utils/dashboard_photo_service.dart';
import 'package:evsense/core/utils/number_format_utils.dart';
import 'package:evsense/core/utils/trip_validators.dart';
import 'package:evsense/core/widgets/dashboard_photo_card.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/features/permissions/application/permission_guard_notifier.dart';
import 'package:evsense/features/profile/application/profile_notifier.dart';
import 'package:evsense/features/trip_logger/application/gps_readiness_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_notifier.dart';
import 'package:evsense/features/trip_logger/application/trip_recorder_state.dart';

/// Fetches the ending odometer of the latest completed trip for [vehicleId]
/// so drivers can sanity-check their starting odometer input.
final latestOdometerProvider = FutureProvider.autoDispose
    .family<double?, String>((ref, vehicleId) async {
      try {
        return await ref
            .watch(tripRepositoryProvider)
            .getLatestCompletedOdometerKm(vehicleId: vehicleId);
      } catch (_) {
        return null;
      }
    });

class HomePreTripScreen extends ConsumerStatefulWidget {
  const HomePreTripScreen({super.key});

  @override
  ConsumerState<HomePreTripScreen> createState() => _HomePreTripScreenState();
}

class _HomePreTripScreenState extends ConsumerState<HomePreTripScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _socController = TextEditingController();
  final _odoController = TextEditingController();

  String? _startPhotoPath;
  bool _isCapturingPhoto = false;
  bool _hasAttemptedSubmit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _socController.addListener(_onFormFieldChanged);
    _odoController.addListener(_onFormFieldChanged);
    Future.microtask(_bootstrap);
  }

  void _onFormFieldChanged() {
    if (!mounted || !_hasAttemptedSubmit) return;
    _formKey.currentState?.validate();
  }

  Future<void> _bootstrap() async {
    await ref.read(tripRecorderProvider.notifier).checkActiveOrCrashedTrip();
    await ref.read(profileProvider.notifier).load();
    await ref.read(permissionGuardProvider.notifier).refreshStatus();
    if (!mounted) return;
    if (!ref.read(tripRecorderProvider).isRecording) {
      await ref.read(gpsReadinessProvider.notifier).startMonitoring();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(permissionGuardProvider.notifier).refreshStatus();
      final phase = ref.read(tripRecorderProvider).phase;
      if (phase != TripRecorderPhase.starting &&
          phase != TripRecorderPhase.stopping) {
        ref
            .read(tripRecorderProvider.notifier)
            .checkActiveOrCrashedTrip(force: true);
      }
      if (!ref.read(tripRecorderProvider).isRecording) {
        ref.read(gpsReadinessProvider.notifier).startMonitoring();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _socController.removeListener(_onFormFieldChanged);
    _odoController.removeListener(_onFormFieldChanged);
    _socController.dispose();
    _odoController.dispose();
    super.dispose();
  }

  Future<void> _captureStartPhoto() async {
    setState(() => _isCapturingPhoto = true);
    try {
      final photoService = ref.read(dashboardPhotoServiceProvider);
      final previousPath = _startPhotoPath;
      final path = await photoService.captureAndCompress(prefix: 'dash_start');
      if (!mounted) return;
      if (path != null) {
        if (previousPath != null && previousPath != path) {
          await photoService.deletePhoto(previousPath);
        }
        setState(() => _startPhotoPath = path);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to capture dashboard photo: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _isCapturingPhoto = false);
      }
    }
  }

  Future<void> _removeStartPhoto() async {
    final path = _startPhotoPath;
    setState(() => _startPhotoPath = null);
    await ref.read(dashboardPhotoServiceProvider).deletePhoto(path);
  }

  Future<void> _startTrip() async {
    FocusScope.of(context).unfocus();
    if (!_hasAttemptedSubmit) {
      setState(() => _hasAttemptedSubmit = true);
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final soc = TripValidators.parseNumber(_socController.text)!;
    final odo = TripValidators.parseNumber(_odoController.text)!;
    final profile = ref.read(profileProvider);

    await ref.read(gpsReadinessProvider.notifier).stopMonitoring();

    final started = await ref
        .read(tripRecorderProvider.notifier)
        .startTrip(
          startSoc: soc,
          startOdoKm: odo,
          driverId: profile.selectedDriverId,
          vehicleId: profile.selectedVehicleId,
          startPhotoPath: _startPhotoPath,
        );

    if (!mounted) return;
    if (started) {
      _socController.clear();
      _odoController.clear();
      setState(() {
        _startPhotoPath = null;
        _hasAttemptedSubmit = false;
      });
      context.push(AppRoutes.recording);
    } else {
      await ref.read(gpsReadinessProvider.notifier).startMonitoring();
    }
  }

  Future<void> _resumeRecoveredTrip() async {
    await ref.read(gpsReadinessProvider.notifier).stopMonitoring();
    final resumed = await ref
        .read(tripRecorderProvider.notifier)
        .resumeRecoveredTrip();
    if (!mounted) return;
    if (resumed) {
      context.push(AppRoutes.recording);
    } else {
      await ref.read(gpsReadinessProvider.notifier).startMonitoring();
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
    await ref.read(gpsReadinessProvider.notifier).startMonitoring();
  }

  Future<void> _showRenameDriverDialog(Driver driver) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDriverDialog(driver: driver),
    );
    if (newName == null) return;
    await ref
        .read(profileProvider.notifier)
        .renameDriver(driverId: driver.driverId, newDisplayName: newName);
  }

  Future<void> _showDriverSelectorSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) =>
          _DriverSelectorSheet(onRenameDriver: _showRenameDriverDialog),
    );
  }

  Future<void> _showVehicleSelectorSheet() async {
    final profile = ref.read(profileProvider);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Select EV Model',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final vehicle in profile.vehicles)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      vehicle.vehicleId == profile.selectedVehicleId
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: vehicle.vehicleId == profile.selectedVehicleId
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    title: Text(
                      vehicle.displayLabel,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${vehicle.batteryKwh} kWh (${vehicle.batteryType ?? '-'}) • '
                      '${vehicle.ratedRangeKm?.toStringAsFixed(0) ?? '-'} km (${vehicle.rangeStandard ?? '-'})',
                    ),
                    onTap: () async {
                      await ref
                          .read(profileProvider.notifier)
                          .selectVehicle(vehicle.vehicleId);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final recorderState = ref.watch(tripRecorderProvider);
    final permissionState = ref.watch(permissionGuardProvider);
    final profileState = ref.watch(profileProvider);
    final gpsState = ref.watch(gpsReadinessProvider);
    final latestOdoAsync = ref.watch(
      latestOdometerProvider(profileState.selectedVehicleId),
    );
    final latestOdo = latestOdoAsync.valueOrNull;

    final isBusy =
        recorderState.phase == TripRecorderPhase.starting ||
        recorderState.phase == TripRecorderPhase.stopping ||
        recorderState.isRecording;

    return ResponsiveScaffold(
      appBar: AppBar(
        title: const Text('EVSense Logger'),
        actions: [
          IconButton(
            tooltip: 'Trip History',
            onPressed: () => context.push(AppRoutes.history),
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'Permissions & Battery',
            onPressed: () => context.push(AppRoutes.permissions),
            icon: Icon(
              permissionState.allRequiredReady
                  ? Icons.verified_user_outlined
                  : Icons.shield_outlined,
              color: permissionState.allRequiredReady
                  ? AppColors.primary
                  : AppColors.warning,
            ),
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
          if (!permissionState.allRequiredReady) ...[
            _PermissionAlertCard(
              completedCount: permissionState.completedRequiredCount,
              onOpenPermissions: () => context.push(AppRoutes.permissions),
            ),
            const SizedBox(height: 12),
          ],
          _PreTripHeader(
            gpsState: gpsState,
            onRefreshGps: () =>
                ref.read(gpsReadinessProvider.notifier).startMonitoring(),
            onOpenPermissions: () => context.push(AppRoutes.permissions),
          ),
          const SizedBox(height: 8),
          _ProfileSelectorRow(
            driverLabel: 'Driver: ${profileState.driverChipLabel}',
            vehicleLabel: 'EV: ${profileState.selectedVehicle.displayLabel}',
            onTapDriver: _showDriverSelectorSheet,
            onTapVehicle: _showVehicleSelectorSheet,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                autovalidateMode: _hasAttemptedSubmit
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Pre-Trip Dashboard',
                        maxLines: 1,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Enter dashboard battery & odometer',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('pre_trip_soc_field'),
                            controller: _socController,
                            enabled: !isBusy,
                            keyboardType: const TextInputType.numberWithOptions(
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
                            decoration: const InputDecoration(
                              labelText: 'Battery',
                              hintText: 'e.g. 85',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              prefixIcon: Icon(
                                Icons.battery_charging_full_rounded,
                                color: AppColors.textSecondary,
                                size: 18,
                              ),
                              prefixIconConstraints: BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              suffixText: '%',
                            ),
                            validator: (value) => TripValidators.validateSoc(
                              value,
                              fieldLabel: 'Start Battery %',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('pre_trip_odo_field'),
                            controller: _odoController,
                            enabled: !isBusy,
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
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              labelText: 'Odometer',
                              hintText: latestOdo != null
                                  ? NumberFormatUtils.formatPlain(latestOdo)
                                  : '12272',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              prefixIcon: const Icon(
                                Icons.speed_rounded,
                                color: AppColors.textSecondary,
                                size: 18,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              suffixText: 'km',
                            ),
                            validator: TripValidators.validateStartOdometer,
                          ),
                        ),
                      ],
                    ),
                    if (latestOdo != null) ...[
                      const SizedBox(height: 8),
                      InkWell(
                        key: const ValueKey('fill_latest_odo_button'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: isBusy
                            ? null
                            : () {
                                _odoController.text =
                                    NumberFormatUtils.formatPlain(latestOdo);
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Last trip odometer: ${NumberFormatUtils.formatOdo(latestOdo)}',
                                  key: const ValueKey('latest_odo_hint_text'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'Tap to fill',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primaryButton,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DashboardPhotoCard(
                      title: 'Photo (Optional)',
                      photoPath: _startPhotoPath,
                      isCapturing: _isCapturingPhoto,
                      compact: true,
                      onCapture: _captureStartPhoto,
                      onRemove: _removeStartPhoto,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const ValueKey('start_trip_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                      onPressed: isBusy ? null : _startTrip,
                      icon: recorderState.phase == TripRecorderPhase.starting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.play_arrow_rounded, size: 26),
                      label: Text(
                        recorderState.phase == TripRecorderPhase.starting
                            ? 'Starting telemetry...'
                            : 'Start Trip',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fetches the app version label (e.g. `v1.0.2`) for the compact header.
final appVersionLabelProvider = FutureProvider.autoDispose<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return 'v${info.version}';
  } catch (_) {
    return '';
  }
});

class _PreTripHeader extends ConsumerWidget {
  const _PreTripHeader({
    required this.gpsState,
    required this.onRefreshGps,
    required this.onOpenPermissions,
  });

  final GpsReadinessState gpsState;
  final VoidCallback onRefreshGps;
  final VoidCallback onOpenPermissions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionLabelProvider).valueOrNull ?? '';
    final isPermissionMissing =
        gpsState.status == GpsReadinessStatus.permissionRequired;
    final (Color dot, String label) = switch (gpsState.status) {
      GpsReadinessStatus.ready => (
        AppColors.primary,
        'GPS ±${gpsState.accuracyM?.toStringAsFixed(0) ?? '-'}m',
      ),
      GpsReadinessStatus.lowAccuracy => (
        AppColors.warning,
        'GPS ±${gpsState.accuracyM?.toStringAsFixed(0) ?? '-'}m',
      ),
      GpsReadinessStatus.checking => (AppColors.warning, 'GPS Searching'),
      GpsReadinessStatus.permissionRequired => (AppColors.danger, 'Enable GPS'),
      _ => (AppColors.danger, 'GPS Unavailable'),
    };

    return Row(
      children: [
        Expanded(
          child: Text(
            version,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: isPermissionMissing
              ? 'Tap to configure location permission'
              : 'Tap to refresh GPS signal',
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(999),
              boxShadow: AppColors.cardShadow,
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                key: const ValueKey('gps_status_pill'),
                borderRadius: BorderRadius.circular(999),
                onTap: isPermissionMissing ? onOpenPermissions : onRefreshGps,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        isPermissionMissing
                            ? Icons.tune_rounded
                            : Icons.refresh_rounded,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProfileSelectorRow extends StatelessWidget {
  const _ProfileSelectorRow({
    required this.driverLabel,
    required this.vehicleLabel,
    required this.onTapDriver,
    required this.onTapVehicle,
  });

  final String driverLabel;
  final String vehicleLabel;
  final VoidCallback onTapDriver;
  final VoidCallback onTapVehicle;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ActionChip(
          key: const ValueKey('driver_selector_chip'),
          avatar: const Icon(
            Icons.person_outline_rounded,
            size: 18,
            color: AppColors.primaryButton,
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(driverLabel)),
              const SizedBox(width: 4),
              const Icon(
                Icons.edit_outlined,
                size: 15,
                color: AppColors.primaryButton,
              ),
            ],
          ),
          onPressed: onTapDriver,
        ),
        ActionChip(
          key: const ValueKey('vehicle_selector_chip'),
          avatar: const Icon(
            Icons.electric_car_outlined,
            size: 18,
            color: AppColors.primary,
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(vehicleLabel)),
              const SizedBox(width: 2),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 17,
                color: AppColors.textSecondary,
              ),
            ],
          ),
          onPressed: onTapVehicle,
        ),
      ],
    );
  }
}

class _PermissionAlertCard extends StatelessWidget {
  const _PermissionAlertCard({
    required this.completedCount,
    required this.onOpenPermissions,
  });

  final int completedCount;
  final VoidCallback onOpenPermissions;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.warningSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        side: const BorderSide(color: AppColors.warning),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.shield_outlined, color: AppColors.warning),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'System setup: $completedCount/4 ready',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: onOpenPermissions,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 42),
                foregroundColor: AppColors.warning,
                side: const BorderSide(color: AppColors.warning),
              ),
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text('Check Permissions'),
            ),
          ],
        ),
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
    final shortId = trip.tripId.length >= 6
        ? trip.tripId.substring(0, 6)
        : trip.tripId;

    return Card(
      color: AppColors.warningSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        side: const BorderSide(color: AppColors.warning, width: 1),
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
                    'Unfinished Trip Found (Crash Recovery)',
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
              'Trip #$shortId • Start ${NumberFormatUtils.formatSoc(trip.startSoc)} / '
              '${NumberFormatUtils.formatOdo(trip.startOdoKm)} • $savedPoints pts '
              '(${gpsDistanceKm.toStringAsFixed(1)} km)',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onResume,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Resume'),
                ),
                OutlinedButton.icon(
                  onPressed: onFinishEndTrip,
                  icon: const Icon(Icons.flag_outlined),
                  label: const Text('Finish & Enter End Values'),
                ),
                TextButton(
                  onPressed: onAbort,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  child: const Text('Abort Trip'),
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
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        side: const BorderSide(color: AppColors.primary, width: 1),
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
                  'Recording trip in background',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '$timeStr • ${gpsDistanceKm.toStringAsFixed(1)} km • $pointCount pts',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: onOpenHud,
              icon: const Icon(Icons.speed_rounded),
              label: const Text('Open HUD'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.dangerSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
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
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w500,
                ),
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

class _RenameDriverDialog extends StatefulWidget {
  const _RenameDriverDialog({required this.driver});

  final Driver driver;

  @override
  State<_RenameDriverDialog> createState() => _RenameDriverDialogState();
}

class _RenameDriverDialogState extends State<_RenameDriverDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.driver.hasCustomNickname ? widget.driver.uiLabel : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit Driver Nickname (${widget.driver.driverId})'),
      content: TextField(
        key: const ValueKey('rename_driver_field'),
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(
          labelText: 'Display Nickname',
          hintText: 'e.g. Dad, Mom, Alex',
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('save_driver_nickname_button'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _DriverSelectorSheet extends ConsumerStatefulWidget {
  const _DriverSelectorSheet({required this.onRenameDriver});

  final Future<void> Function(Driver driver) onRenameDriver;

  @override
  ConsumerState<_DriverSelectorSheet> createState() =>
      _DriverSelectorSheetState();
}

class _DriverSelectorSheetState extends ConsumerState<_DriverSelectorSheet> {
  late final TextEditingController _idController;
  final TextEditingController _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initialProfile = ref.read(profileProvider);
    _idController = TextEditingController(
      text: initialProfile.nextSuggestedDriverId,
    );
  }

  @override
  void dispose() {
    _idController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final drivers = profile.drivers.isNotEmpty
        ? profile.drivers
        : [
            Driver(
              driverId: profile.selectedDriverId,
              displayName: profile.selectedDriverId,
              createdAtUtc: '',
            ),
          ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Manage Drivers',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Tap a driver to switch, or tap the pencil icon to set a nickname (IDs D01, D02 are preserved in SQLite).',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontSize: 13),
            ),
            const SizedBox(height: 12),
            for (final driver in drivers)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  driver.driverId == profile.selectedDriverId
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: driver.driverId == profile.selectedDriverId
                      ? AppColors.primary
                      : AppColors.textSecondary,
                ),
                title: Text(
                  driver.uiLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  driver.hasCustomNickname
                      ? 'ID ${driver.driverId}'
                      : 'ID ${driver.driverId} • Tap pencil to set nickname',
                  style: const TextStyle(fontSize: 12.5),
                ),
                trailing: IconButton(
                  key: ValueKey('edit_driver_${driver.driverId}'),
                  tooltip: 'Edit nickname ${driver.driverId}',
                  onPressed: () => widget.onRenameDriver(driver),
                  icon: const Icon(
                    Icons.edit_outlined,
                    color: AppColors.primaryButton,
                  ),
                ),
                onTap: () async {
                  await ref
                      .read(profileProvider.notifier)
                      .selectDriver(driver.driverId);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            const Divider(height: 24),
            Text(
              'Add New Driver',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _idController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'ID',
                      hintText: 'D02',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Nickname',
                      hintText: 'e.g. Dad, Mom',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                final id = _idController.text.trim();
                final name = _nameController.text.trim();
                if (id.isEmpty || name.isEmpty) return;
                await ref
                    .read(profileProvider.notifier)
                    .addDriver(driverId: id, displayName: name);
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add & Select Driver'),
            ),
          ],
        ),
      ),
    );
  }
}
