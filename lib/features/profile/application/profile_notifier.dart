import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:evsense/core/constants/default_vehicle.dart';
import 'package:evsense/core/database/database_providers.dart';
import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/vehicle.dart';

class ProfileState {
  const ProfileState({
    this.isLoading = false,
    this.drivers = const [],
    this.vehicles = const [DefaultSeedData.omodaC5Ev2026MaxPlus],
    this.selectedDriverId = DefaultSeedData.defaultDriverId,
    this.selectedVehicleId = DefaultSeedData.defaultVehicleId,
  });

  final bool isLoading;
  final List<Driver> drivers;
  final List<Vehicle> vehicles;
  final String selectedDriverId;
  final String selectedVehicleId;

  Driver? get selectedDriver {
    for (final driver in drivers) {
      if (driver.driverId == selectedDriverId) return driver;
    }
    return drivers.isNotEmpty ? drivers.first : null;
  }

  Vehicle get selectedVehicle {
    for (final vehicle in vehicles) {
      if (vehicle.vehicleId == selectedVehicleId) return vehicle;
    }
    return vehicles.isNotEmpty
        ? vehicles.first
        : DefaultSeedData.omodaC5Ev2026MaxPlus;
  }

  /// Shows the friendly nickname (e.g. `พ่อ`), falling back to `D01` if unset.
  String get driverChipLabel =>
      selectedDriver?.uiLabel ?? selectedDriverId;

  /// Resolves a [driverId] to its friendly nickname for HUD & End-Trip screens.
  String displayLabelForDriverId(String driverId) {
    for (final driver in drivers) {
      if (driver.driverId == driverId) return driver.uiLabel;
    }
    return driverId;
  }

  /// Suggests the next sequential driver code (`D02`, `D03`, ...).
  String get nextSuggestedDriverId {
    var maxNum = 1;
    final regex = RegExp(r'^D(\d+)$');
    for (final driver in drivers) {
      final match = regex.firstMatch(driver.driverId.toUpperCase());
      if (match != null) {
        final numVal = int.tryParse(match.group(1) ?? '');
        if (numVal != null && numVal > maxNum) {
          maxNum = numVal;
        }
      }
    }
    return 'D${(maxNum + 1).toString().padLeft(2, '0')}';
  }

  ProfileState copyWith({
    bool? isLoading,
    List<Driver>? drivers,
    List<Vehicle>? vehicles,
    String? selectedDriverId,
    String? selectedVehicleId,
  }) {
    return ProfileState(
      isLoading: isLoading ?? this.isLoading,
      drivers: drivers ?? this.drivers,
      vehicles: vehicles ?? this.vehicles,
      selectedDriverId: selectedDriverId ?? this.selectedDriverId,
      selectedVehicleId: selectedVehicleId ?? this.selectedVehicleId,
    );
  }
}

final profileProvider = NotifierProvider<ProfileNotifier, ProfileState>(
  ProfileNotifier.new,
);

class ProfileNotifier extends Notifier<ProfileState> {
  static const String _prefDriverKey = 'evsense_selected_driver_id';
  static const String _prefVehicleKey = 'evsense_selected_vehicle_id';

  bool _loaded = false;

  @override
  ProfileState build() {
    return const ProfileState();
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;

    state = state.copyWith(isLoading: true);
    try {
      final driverRepo = ref.read(driverRepositoryProvider);
      final vehicleRepo = ref.read(vehicleRepositoryProvider);

      final drivers = await driverRepo.getAll();
      final vehicles = await vehicleRepo.getAll();

      String savedDriverId = DefaultSeedData.defaultDriverId;
      String savedVehicleId = DefaultSeedData.defaultVehicleId;
      try {
        final prefs = await SharedPreferences.getInstance();
        savedDriverId =
            prefs.getString(_prefDriverKey) ?? DefaultSeedData.defaultDriverId;
        savedVehicleId = prefs.getString(_prefVehicleKey) ??
            DefaultSeedData.defaultVehicleId;
      } catch (_) {
        // Fallback to defaults if SharedPreferences is unavailable.
      }

      final validDriverId = drivers.any((d) => d.driverId == savedDriverId)
          ? savedDriverId
          : (drivers.isNotEmpty
              ? drivers.first.driverId
              : DefaultSeedData.defaultDriverId);

      final validVehicleId = vehicles.any((v) => v.vehicleId == savedVehicleId)
          ? savedVehicleId
          : (vehicles.isNotEmpty
              ? vehicles.first.vehicleId
              : DefaultSeedData.defaultVehicleId);

      state = ProfileState(
        isLoading: false,
        drivers: drivers,
        vehicles: vehicles.isNotEmpty
            ? vehicles
            : const [DefaultSeedData.omodaC5Ev2026MaxPlus],
        selectedDriverId: validDriverId,
        selectedVehicleId: validVehicleId,
      );
    } catch (_) {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> selectDriver(String driverId) async {
    state = state.copyWith(selectedDriverId: driverId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefDriverKey, driverId);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  Future<void> selectVehicle(String vehicleId) async {
    state = state.copyWith(selectedVehicleId: vehicleId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefVehicleKey, vehicleId);
    } catch (_) {
      // Best-effort persistence.
    }
  }

  /// Updates the friendly nickname (`display_name`) of an existing driver
  /// while keeping `driver_id` (e.g. `D01`) unchanged in SQLite.
  Future<void> renameDriver({
    required String driverId,
    required String newDisplayName,
  }) async {
    final normalizedId = driverId.trim().toUpperCase();
    if (normalizedId.isEmpty) return;

    final trimmedName = newDisplayName.trim();
    final storedName = trimmedName.isEmpty ? normalizedId : trimmedName;

    Driver? existing;
    for (final d in state.drivers) {
      if (d.driverId == normalizedId) {
        existing = d;
        break;
      }
    }

    final updated = Driver(
      driverId: normalizedId,
      displayName: storedName,
      createdAtUtc:
          existing?.createdAtUtc ?? DateTime.now().toUtc().toIso8601String(),
    );

    final nextDrivers = [
      for (final d in state.drivers)
        if (d.driverId == normalizedId) updated else d,
      if (existing == null) updated,
    ];
    state = state.copyWith(drivers: nextDrivers);

    try {
      await ref.read(driverRepositoryProvider).upsert(updated);
    } catch (_) {
      // Keep in-memory update if DB is unavailable in unit/widget tests.
    }
  }

  Future<void> addDriver({
    required String driverId,
    required String displayName,
  }) async {
    final normalizedId = driverId.trim().toUpperCase();
    final normalizedName = displayName.trim();
    if (normalizedId.isEmpty || normalizedName.isEmpty) return;

    final driver = Driver(
      driverId: normalizedId,
      displayName: normalizedName,
      createdAtUtc: DateTime.now().toUtc().toIso8601String(),
    );

    final exists = state.drivers.any((d) => d.driverId == normalizedId);
    final nextDrivers = exists
        ? [
            for (final d in state.drivers)
              if (d.driverId == normalizedId) driver else d,
          ]
        : [...state.drivers, driver];
    state = state.copyWith(
      drivers: nextDrivers,
      selectedDriverId: normalizedId,
    );

    try {
      await ref.read(driverRepositoryProvider).upsert(driver);
    } catch (_) {
      // Best-effort persistence in test environments.
    }
    await selectDriver(normalizedId);
  }
}
