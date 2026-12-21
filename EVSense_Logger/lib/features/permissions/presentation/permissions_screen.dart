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
        title: const Text('ตรวจสิทธิ์ระบบและแบตเตอรี่'),
        actions: [
          IconButton(
            tooltip: 'รีเฟรชสถานะสิทธิ์',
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
                borderRadius: BorderRadius.circular(14),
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
            'ขั้นตอนตรวจสิทธิ์บังคับ (GPS พื้นหลัง)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          _PermissionStepCard(
            stepNumber: '1',
            title: 'ตำแหน่ง GPS — ขั้นที่ 1 (ขณะใช้แอป)',
            description:
                'ขอสิทธิ์เข้าถึงตำแหน่งความแม่นยำสูง (Fine Location) ก่อนเป็นอันดับแรก',
            granted: state.locationWhenInUseGranted,
            buttonLabel: 'อนุญาตตำแหน่ง (ขณะใช้แอป)',
            onAction: notifier.requestLocationWhenInUse,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '2',
            title: 'ตำแหน่ง GPS — ขั้นที่ 2 (อนุญาตตลอดเวลา)',
            description:
                'จำเป็นเพื่อให้เก็บพิกัดต่อเนื่องเมื่อล็อกหน้าจอหรือสลับไปเปิด Google Maps',
            granted: state.locationAlwaysGranted,
            buttonLabel: 'อนุญาตตำแหน่งตลอดเวลา',
            enabled: state.locationWhenInUseGranted,
            disabledHint: 'กรุณาทำขั้นที่ 1 ให้ผ่านก่อน',
            onAction: notifier.requestLocationAlways,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '3',
            title: 'การแจ้งเตือน (Notification)',
            description: state.androidSdkInt != null &&
                    state.androidSdkInt! < 33
                ? 'Android ${state.androidSdkInt! == 30 ? '11' : 'รุ่นต่ำกว่า 13'} เปิดสิทธิ์แจ้งเตือนให้อัตโนมัติแล้ว'
                : 'จำเป็นสำหรับแสดงแถบสถานะบันทึกทริปบน Android 13 ขึ้นไป',
            granted: state.notificationGranted,
            buttonLabel: 'อนุญาตการแจ้งเตือน',
            onAction: notifier.requestNotification,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '4',
            title: 'ปลดล็อกประหยัดแบตเตอรี่ (Unrestricted)',
            description:
                'ป้องกันระบบ Android ปิดแอปกลางคันระหว่างขับขี่ทางไกล',
            granted: state.batteryOptimizationIgnored,
            buttonLabel: 'ปลดล็อกโหมดประหยัดแบตเตอรี่',
            onAction: notifier.requestBatteryOptimization,
            secondaryActionLabel: 'เปิดหน้าตั้งค่าแอป',
            onSecondaryAction: notifier.openSystemAppSettings,
          ),
          const SizedBox(height: 10),
          _PermissionStepCard(
            stepNumber: '5',
            title: 'กล้องถ่ายรูปหน้าปัด (ไม่บังคับ)',
            description:
                'ใช้สำหรับถ่ายรูปหน้าปัดเริ่มต้น/ปลายทางเพื่อตรวจสอบย้อนหลัง สามารถข้ามได้',
            granted: state.cameraGranted,
            isOptional: true,
            buttonLabel: 'ขอสิทธิ์กล้องถ่ายรูป',
            onAction: notifier.requestCamera,
          ),
          const SizedBox(height: 20),
          Text(
            'คู่มือปลดล็อกแบตเตอรี่แยกตามยี่ห้อมือถือ',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            state.deviceManufacturer.isNotEmpty
                ? 'ตรวจพบยี่ห้อเครื่อง: ${state.deviceManufacturer} — เลือกดูขั้นตอนเพิ่มเติมได้ด้านล่าง'
                : 'เลือกยี่ห้อมือถือของคุณเพื่อตั้งค่าไม่ให้ระบบปิดแอปในพื้นหลัง',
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
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: ready ? AppColors.primary : AppColors.warning,
        ),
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
                  ready
                      ? Icons.verified_user_rounded
                      : Icons.shield_outlined,
                  color: ready ? AppColors.primary : AppColors.warning,
                ),
                Text(
                  ready
                      ? 'เครื่องพร้อมบันทึกทริปเต็มรูปแบบ'
                      : 'ตั้งค่าสิทธิ์บังคับแล้ว ${state.completedRequiredCount}/4 ข้อ',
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
                  ? 'สิทธิ์ GPS ตลอดเวลา การแจ้งเตือน และแบตเตอรี่ครบถ้วน สามารถล็อกหน้าจอระหว่างขับขี่ได้อย่างปลอดภัย'
                  : 'กรุณาอนุญาตสิทธิ์ทีละขั้นตอนตามลำดับ (Android 11+ ต้องขอตำแหน่ง "ขณะใช้แอป" ก่อนจึงขอ "ตลอดเวลา" ได้)',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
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
            label: 'ผ่านแล้ว',
            tone: StatusTone.success,
            icon: Icons.check_circle_rounded,
          )
        : isOptional
            ? const StatusBadge(
                label: 'ไม่บังคับ',
                tone: StatusTone.neutral,
              )
            : const StatusBadge(
                label: 'ต้องอนุญาต',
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
            Text(
              description,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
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
  const _OemBatteryGuideCard({
    required this.oem,
    required this.onOpenSettings,
  });

  final OemBrand oem;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final (String title, List<String> steps) = switch (oem) {
      OemBrand.realmeOppo => (
          'realme / OPPO (realme UI / ColorOS)',
          [
            'เปิด การตั้งค่าแอป (App Info) ของ EVSense Logger',
            'แตะ "การใช้แบตเตอรี่ (Battery usage)" → เปิด "อนุญาตการทำงานเบื้องหลัง (Allow background activity)" และ "อนุญาตเริ่มต้นอัตโนมัติ (Allow auto-launch)"',
            'ในหน้า Recent Apps แตะไอคอน 3 จุดของแอปแล้วเลือก "ล็อก (Lock)" เพื่อกันระบบเคลียร์ RAM',
          ],
        ),
      OemBrand.samsung => (
          'Samsung (One UI)',
          [
            'เปิด การตั้งค่าแอป (App Info) ของ EVSense Logger → แตะ "แบตเตอรี่ (Battery)"',
            'เลือกเป็น "ไม่จำกัด (Unrestricted)"',
            'ไปที่ Settings → Battery → Background usage limits → ตรวจสอบว่า EVSense ไม่ได้อยู่ใน Sleeping / Deep sleeping apps',
          ],
        ),
      OemBrand.xiaomi => (
          'Xiaomi / Redmi / POCO (MIUI / HyperOS)',
          [
            'เปิด การตั้งค่าแอป (App Info) ของ EVSense Logger',
            'เปิด "เริ่มต้นอัตโนมัติ (Autostart)"',
            'แตะ "ประหยัดแบตเตอรี่ (Battery saver)" → เลือก "ไม่มีข้อจำกัด (No restrictions)"',
          ],
        ),
      OemBrand.vivo => (
          'Vivo / iQOO (Funtouch OS)',
          [
            'เปิด การตั้งค่าแอป (App Info) ของ EVSense Logger → แตะ "แบตเตอรี่ (Battery)"',
            'เลือก "อนุญาตการใช้พลังงานเบื้องหลังสูง (Allow high background power consumption)"',
            'ในหน้า App Info → Permissions → เปิด Autostart (หากมี)',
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
              label: const Text('เปิดหน้าตั้งค่าแอป EVSense'),
            ),
          ],
        ),
      ),
    );
  }
}
