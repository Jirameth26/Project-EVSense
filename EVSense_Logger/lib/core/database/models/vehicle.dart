class Vehicle {
  const Vehicle({
    required this.vehicleId,
    required this.brand,
    required this.model,
    required this.modelYear,
    this.batteryType,
    required this.batteryKwh,
    this.motorHp,
    this.ratedRangeKm,
    this.rangeStandard,
    this.dcMaxKw,
    this.curbWeightKg,
  });

  final String vehicleId;
  final String brand;
  final String model;
  final int modelYear;
  final String? batteryType;
  final double batteryKwh;
  final int? motorHp;
  final double? ratedRangeKm;
  final String? rangeStandard;
  final double? dcMaxKw;
  final double? curbWeightKg;

  String get displayLabel => '$brand $model $modelYear';

  Map<String, Object?> toMap() => {
        'vehicle_id': vehicleId,
        'brand': brand,
        'model': model,
        'model_year': modelYear,
        'battery_type': batteryType,
        'battery_kwh': batteryKwh,
        'motor_hp': motorHp,
        'rated_range_km': ratedRangeKm,
        'range_standard': rangeStandard,
        'dc_max_kw': dcMaxKw,
        'curb_weight_kg': curbWeightKg,
      };

  factory Vehicle.fromMap(Map<String, Object?> map) => Vehicle(
        vehicleId: map['vehicle_id'] as String,
        brand: map['brand'] as String,
        model: map['model'] as String,
        modelYear: (map['model_year'] as num).toInt(),
        batteryType: map['battery_type'] as String?,
        batteryKwh: (map['battery_kwh'] as num).toDouble(),
        motorHp: (map['motor_hp'] as num?)?.toInt(),
        ratedRangeKm: (map['rated_range_km'] as num?)?.toDouble(),
        rangeStandard: map['range_standard'] as String?,
        dcMaxKw: (map['dc_max_kw'] as num?)?.toDouble(),
        curbWeightKg: (map['curb_weight_kg'] as num?)?.toDouble(),
      );
}
