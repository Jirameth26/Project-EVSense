class Driver {
  const Driver({
    required this.driverId,
    required this.displayName,
    required this.createdAtUtc,
  });

  final String driverId;
  final String displayName;
  final String createdAtUtc;

  Map<String, Object?> toMap() => {
        'driver_id': driverId,
        'display_name': displayName,
        'created_at_utc': createdAtUtc,
      };

  factory Driver.fromMap(Map<String, Object?> map) => Driver(
        driverId: map['driver_id'] as String,
        displayName: map['display_name'] as String,
        createdAtUtc: map['created_at_utc'] as String,
      );
}
