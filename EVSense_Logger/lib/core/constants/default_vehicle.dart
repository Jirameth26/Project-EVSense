import 'package:evsense/core/database/models/driver.dart';
import 'package:evsense/core/database/models/vehicle.dart';

/// Default vehicle & driver seed values (Section 1 & Section 4.1).
abstract final class DefaultSeedData {
  static const String defaultVehicleId = 'omoda_c5_ev_2026_max_plus';
  static const String defaultDriverId = 'D01';

  static const Vehicle omodaC5Ev2026MaxPlus = Vehicle(
    vehicleId: defaultVehicleId,
    brand: 'OMODA',
    model: 'C5 EV MAX+',
    modelYear: 2026,
    batteryType: 'LFP',
    batteryKwh: 50.6,
    motorHp: 211,
    ratedRangeKm: 422.0,
    rangeStandard: 'NEDC',
    dcMaxKw: 110.0,
    curbWeightKg: null,
  );

  static Driver defaultDriver(DateTime nowUtc) => Driver(
        driverId: defaultDriverId,
        displayName: 'D01 (ผู้ขับหลัก)',
        createdAtUtc: nowUtc.toUtc().toIso8601String(),
      );
}
