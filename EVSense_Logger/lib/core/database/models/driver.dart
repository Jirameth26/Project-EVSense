class Driver {
  const Driver({
    required this.driverId,
    required this.displayName,
    required this.createdAtUtc,
  });

  final String driverId;
  final String displayName;
  final String createdAtUtc;

  static const String _legacyDefaultDisplayName = 'D01 (ผู้ขับหลัก)';

  /// Returns the user-friendly nickname for UI display, falling back to
  /// [driverId] (e.g. `D01`) when no custom nickname has been set yet.
  String get uiLabel {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty ||
        trimmed == driverId ||
        trimmed == _legacyDefaultDisplayName) {
      return driverId;
    }
    return trimmed;
  }

  /// True if the driver has a custom nickname distinct from [driverId].
  bool get hasCustomNickname => uiLabel != driverId;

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
