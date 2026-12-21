import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/repositories/driver_repository.dart';
import 'package:evsense/core/database/repositories/telemetry_repository.dart';
import 'package:evsense/core/database/repositories/trip_repository.dart';
import 'package:evsense/core/database/repositories/vehicle_repository.dart';

final databaseHelperProvider = Provider<DatabaseHelper>(
  (ref) => DatabaseHelper.instance,
);

final vehicleRepositoryProvider = Provider<VehicleRepository>(
  (ref) => VehicleRepository(ref.watch(databaseHelperProvider)),
);

final driverRepositoryProvider = Provider<DriverRepository>(
  (ref) => DriverRepository(ref.watch(databaseHelperProvider)),
);

final tripRepositoryProvider = Provider<TripRepository>(
  (ref) => TripRepository(ref.watch(databaseHelperProvider)),
);

final telemetryRepositoryProvider = Provider<TelemetryRepository>(
  (ref) => TelemetryRepository(ref.watch(databaseHelperProvider)),
);
