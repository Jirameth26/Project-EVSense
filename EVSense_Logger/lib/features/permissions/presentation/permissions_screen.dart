import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';
import 'package:evsense/core/widgets/status_badge.dart';
import 'package:evsense/features/permissions/application/permission_guard_notifier.dart';

class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({super.key});

  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen>
    with WidgetsBindingObserver {
  OemBrand? _selectedOemOverride;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(
      () => ref.read(permissionGuardProvider.notifier).refreshStatus(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(permissionGuardProvider.notifier).refreshStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(permissionGuardProvider);
    final notifier = ref.read(permissionGuardProvider.notifier);
    final activeOem = _selectedOemOverride ?? state.detectedOem;

    return ResponsiveScaffold(
      appBar: AppBar(
        title: const Text('Permissions & Battery'),
        actions: [
          IconButton(
            tooltip: 'Refresh status',
            onPressed: state.isLoading ? null : notifier.refreshStatus,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SummaryHeaderCard(state: state),
          if (state.statusMessage != null) ...[
            const SizedBox(height: 12),
            Card(
              color: AppColors.secondarySurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppColors.cardRadius),
                side: const BorderSide(color: AppColors.secondary),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.secondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        state.statusMessage!,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'Required Setup (Background GPS)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          _PermissionStepCard(
            stepNumber: '1',
            title: 'Location — Step 1 (While Using)',
            description: 'Grant fine location access first while using the app.',
            granted: state.locationWhenInUseGranted,
            buttonLabel: 'Allow While Using App',
            onAction: notifier.requestLocationWhenInUse,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '2',
            title: 'Location — Step 2 (All the Time)',
            description: 'Required to keep logging GPS when screen is locked or using Maps.',
            granted: state.locationAlwaysGranted,
            buttonLabel: 'Allow All the Time',
            enabled: state.locationWhenInUseGranted,
            disabledHint: 'Complete Step 1 first',
            onAction: notifier.requestLocationAlways,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '3',
            title: 'Notifications',
            description:
                state.androidSdkInt != null && state.androidSdkInt! < 33
                ? 'Android ${state.androidSdkInt! == 30 ? '11' : '< 13'} enables notifications automatically.'
                : 'Required on Android 13+ to show the active recording notification.',
            granted: state.notificationGranted,
            buttonLabel: 'Allow Notifications',
            onAction: notifier.requestNotification,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '4',
            title: 'Battery Optimization (Unrestricted)',
            description: 'Prevents Android from killing background GPS during long drives.',
            granted: state.batteryOptimizationIgnored,
            buttonLabel: 'Disable Battery Optimization',
            onAction: notifier.requestBatteryOptimization,
            secondaryActionLabel: 'Open App Settings',
            onSecondaryAction: notifier.openSystemAppSettings,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '5',
            title: 'Dashboard Camera (Optional)',
            description: 'Used to capture start/end dashboard photos for verification.',
            granted: state.cameraGranted,
            isOptional: true,
            buttonLabel: 'Allow Camera',
            onAction: notifier.requestCamera,
          ),
          const SizedBox(height: 20),
          Text(
            'OEM Background Battery Guide',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            state.deviceManufacturer.isNotEmpty
                ? 'Detected device: ${state.deviceManufacturer} — see setup steps below.'
                : 'Select your phone brand to prevent background task killing.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _OemChip(
                label: 'realme / OPPO',
                selected: activeOem == OemBrand.realmeOppo,
                onSelected: () =>
                    setState(() => _selectedOemOverride = OemBrand.realmeOppo),
              ),
              _OemChip(
                label: 'Samsung',
                selected: activeOem == OemBrand.samsung,
                onSelected: () =>
                    setState(() => _selectedOemOverride = OemBrand.samsung),
              ),
              _OemChip(
                label: 'Xiaomi / Redmi',
                selected: activeOem == OemBrand.xiaomi,
                onSelected: () =>
                    setState(() => _selectedOemOverride = OemBrand.xiaomi),
              ),
              _OemChip(
                label: 'Vivo',
                selected: activeOem == OemBrand.vivo,
                onSelected: () =>
                    setState(() => _selectedOemOverride = OemBrand.vivo),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _OemBatteryGuideCard(
            oem: activeOem,
            onOpenSettings: notifier.openSystemAppSettings,
          ),
        ],
      ),
    );
  }
}

class _SummaryHeaderCard extends StatelessWidget {
  const _SummaryHeaderCard({required this.state});

  final PermissionGuardState state;

  @override
  Widget build(BuildContext context) {
    final ready = state.allRequiredReady;
    return Card(
      color: ready ? AppColors.primarySurface : AppColors.warningSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppColors.cardRadius),
        side: BorderSide(color: ready ? AppColors.primary : AppColors.warning),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  ready ? Icons.verified_user_rounded : Icons.shield_outlined,
                  color: ready ? AppColors.primary : AppColors.warning,
                ),
                Text(
                  ready
                      ? 'Device Ready for Recording'
                      : 'Required permissions: ${state.completedRequiredCount}/4 ready',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: ready ? AppColors.primary : AppColors.warning,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              ready
                  ? 'Background GPS, notifications, and battery settings are ready. Safe to lock screen while driving.'
                  : 'Grant permissions in order (Android 11+ requires While Using before All the Time).',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PermissionStepCard extends StatelessWidget {
  const _PermissionStepCard({
    required this.stepNumber,
    required this.title,
    required this.description,
    required this.granted,
    required this.buttonLabel,
    required this.onAction,
    this.isOptional = false,
    this.enabled = true,
    this.disabledHint,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  final String stepNumber;
  final String title;
  final String description;
  final bool granted;
  final String buttonLabel;
  final VoidCallback onAction;
  final bool isOptional;
  final bool enabled;
  final String? disabledHint;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final badge = granted
        ? const StatusBadge(
            label: 'Granted',
            tone: StatusTone.success,
            icon: Icons.check_circle_rounded,
          )
        : isOptional
        ? const StatusBadge(label: 'Optional', tone: StatusTone.neutral)
        : const StatusBadge(
            label: 'Required',
            tone: StatusTone.warning,
            icon: Icons.warning_amber_rounded,
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: granted
                      ? AppColors.primary
                      : AppColors.secondarySurface,
                  child: Text(
                    stepNumber,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: granted ? Colors.white : AppColors.secondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      badge,
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(description, style: Theme.of(context).textTheme.bodyMedium),
            if (!enabled && disabledHint != null && !granted) ...[
              const SizedBox(height: 6),
              Text(
                disabledHint!,
                style: const TextStyle(
                  color: AppColors.warning,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (!granted || secondaryActionLabel != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!granted)
                    FilledButton(
                      onPressed: enabled ? onAction : null,
                      child: Text(buttonLabel),
                    ),
                  if (secondaryActionLabel != null && onSecondaryAction != null)
                    OutlinedButton.icon(
                      onPressed: onSecondaryAction,
                      icon: const Icon(Icons.settings_outlined),
                      label: Text(secondaryActionLabel!),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OemChip extends StatelessWidget {
  const _OemChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      selectedColor: AppColors.secondarySurface,
      side: BorderSide(
        color: selected ? AppColors.secondary : AppColors.border,
        width: selected ? 1.5 : 1,
      ),
      labelStyle: TextStyle(
        color: selected ? AppColors.secondary : AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _OemBatteryGuideCard extends StatelessWidget {
  const _OemBatteryGuideCard({required this.oem, required this.onOpenSettings});

  final OemBrand oem;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final (String title, List<String> steps) = switch (oem) {
      OemBrand.realmeOppo => (
        'realme / OPPO (realme UI / ColorOS)',
        [
          'Open App Info for EVSense Logger',
          'Tap Battery usage → enable Allow background activity and Allow auto-launch',
          'In Recent Apps, tap the 3-dot menu and select Lock to prevent RAM cleanup',
        ],
      ),
      OemBrand.samsung => (
        'Samsung (One UI)',
        [
          'Open App Info for EVSense Logger → tap Battery',
          'Select Unrestricted',
          'Go to Settings → Battery → Background usage limits → ensure EVSense is not in Sleeping apps',
        ],
      ),
      OemBrand.xiaomi => (
        'Xiaomi / Redmi / POCO (MIUI / HyperOS)',
        [
          'Open App Info for EVSense Logger',
          'Enable Autostart',
          'Tap Battery saver → select No restrictions',
        ],
      ),
      OemBrand.vivo => (
        'Vivo / iQOO (Funtouch OS)',
        [
          'Open App Info for EVSense Logger → tap Battery',
          'Enable Allow high background power consumption',
          'In App Info → Permissions → enable Autostart (if available)',
        ],
      ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.battery_saver_rounded,
                  color: AppColors.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < steps.length; i++) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}. ',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Expanded(
                      child: Text(
                        steps[i],
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open EVSense App Settings'),
            ),
          ],
        ),
      ),
    );
  }
}
