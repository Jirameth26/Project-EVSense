import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:evsense/core/constants/app_colors.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/vehicle.dart';
import 'package:evsense/core/router/app_router.dart';
import 'package:evsense/core/widgets/responsive_scaffold.dart';

class _Phase0BootstrapData {
  const _Phase0BootstrapData({
    required this.diagnostics,
    required this.defaultVehicle,
    required this.defaultDriver,
  });

  final DatabaseDiagnostics diagnostics;
  final Vehicle? defaultVehicle;
  final Driver? defaultDriver;
}

final _phase0BootstrapProvider = FutureProvider<_Phase0BootstrapData>((
  ref,
) async {
  final dbHelper = ref.watch(databaseHelperProvider);
  final vehicleRepo = ref.watch(vehicleRepositoryProvider);
  final driverRepo = ref.watch(driverRepositoryProvider);

  final diagnostics = await dbHelper.readDiagnostics();
  final vehicle = await vehicleRepo.getById(DefaultSeedData.defaultVehicleId);
  final driver = await driverRepo.getById(DefaultSeedData.defaultDriverId);

  return _Phase0BootstrapData(
    diagnostics: diagnostics,
    defaultVehicle: vehicle,
    defaultDriver: driver,
  );
});

class HomePreTripScreen extends ConsumerWidget {
  const HomePreTripScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bootstrapAsync = ref.watch(_phase0BootstrapProvider);

    return ResponsiveScaffold(
      appBar: AppBar(
        title: const Text('EVSense Logger v1'),
        actions: [
          IconButton(
            tooltip: 'ประวัติทริป',
            onPressed: () => context.push(AppRoutes.history),
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'ตรวจสิทธิ์ระบบ',
            onPressed: () => context.push(AppRoutes.permissions),
            icon: const Icon(Icons.shield_outlined),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Phase 0 Ready',
                          style: TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'Offline-First Foundation',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'ฐานข้อมูล SQLite และสเปครถตั้งต้น',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ตรวจสอบการสร้าง evsense.db, WAL Mode, Foreign Keys และข้อมูลรถตั้งต้นแบบออฟไลน์ 100%',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          bootstrapAsync.when(
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (error, _) => Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ไม่สามารถเปิดฐานข้อมูล evsense.db ได้',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('$error'),
                  ],
                ),
              ),
            ),
            data: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DiagnosticsCard(diagnostics: data.diagnostics),
                const SizedBox(height: 12),
                _SeedCard(
                  vehicle: data.defaultVehicle,
                  driver: data.defaultDriver,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.permissions),
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('หน้าตรวจสิทธิ์'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.recording),
                icon: const Icon(Icons.sensors_rounded),
                label: const Text('หน้า HUD (Phase 1–2)'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.history),
                icon: const Icon(Icons.folder_zip_outlined),
                label: const Text('ประวัติทริป (Phase 3)'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DiagnosticsCard extends StatelessWidget {
  const _DiagnosticsCard({required this.diagnostics});

  final DatabaseDiagnostics diagnostics;

  @override
  Widget build(BuildContext context) {
    final isWal = diagnostics.journalMode.toLowerCase() == 'wal';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SQLite Status (evsense.db)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _KeyValueRow(
              label: 'Journal Mode',
              value: diagnostics.journalMode.toUpperCase(),
              valueColor: isWal ? AppColors.primary : AppColors.warning,
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'Foreign Keys',
              value: diagnostics.foreignKeysEnabled ? 'ON' : 'OFF',
              valueColor: diagnostics.foreignKeysEnabled
                  ? AppColors.primary
                  : AppColors.danger,
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'Busy Timeout',
              value: '${diagnostics.busyTimeoutMs} ms',
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'Tables Seeded',
              value:
                  '${diagnostics.vehicleCount} vehicle • ${diagnostics.driverCount} driver • ${diagnostics.tripCount} trips',
            ),
          ],
        ),
      ),
    );
  }
}

class _SeedCard extends StatelessWidget {
  const _SeedCard({required this.vehicle, required this.driver});

  final Vehicle? vehicle;
  final Driver? driver;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ข้อมูลตั้งต้น (Seed Data)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _KeyValueRow(
              label: 'ผู้ขับขี่เริ่มต้น',
              value: driver?.displayName ?? 'ไม่พบข้อมูล',
            ),
            const Divider(height: 16),
            _KeyValueRow(
              label: 'รุ่นรถกรณีศึกษา',
              value: vehicle?.displayLabel ?? 'ไม่พบข้อมูล',
            ),
            if (vehicle != null) ...[
              const Divider(height: 16),
              _KeyValueRow(
                label: 'แบตเตอรี่ / ระยะทาง',
                value:
                    '${vehicle!.batteryKwh} kWh (${vehicle!.batteryType ?? '-'}) • ${vehicle!.ratedRangeKm?.toStringAsFixed(0) ?? '-'} กม. (${vehicle!.rangeStandard ?? '-'})',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({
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
            ),
          ),
        ),
      ],
    );
  }
}
