class Trip {
  const Trip({
    required this.tripId,
    this.schemaVersion = '1.0',
    required this.appVersion,
    required this.deviceModel,
    required this.driverId,
    required this.vehicleId,
    required this.startTimeUtc,
    this.endTimeUtc,
    required this.timezoneOffsetMin,
    this.durationSec,
    required this.startSoc,
    this.endSoc,
    required this.startOdoKm,
    this.endOdoKm,
    this.odoDistanceKm,
    this.gpsDistanceKm,
    this.dashKwh100km,
    this.calcKwh100km,
    this.driveMode,
    this.acSetting,
    this.passengers,
    this.isRaining = false,
    this.isHeavyTraffic = false,
    this.isHilly = false,
    this.hasAuxLoad = false,
    this.notes,
    this.startPhotoPath,
    this.endPhotoPath,
    required this.status,
    this.qualityFlag,
    this.pointCount = 0,
    this.syncStatus = 'PENDING',
    this.exportedAtUtc,
  });

  final String tripId;
  final String schemaVersion;
  final String appVersion;
  final String deviceModel;
  final String driverId;
  final String vehicleId;

  final String startTimeUtc;
  final String? endTimeUtc;
  final int timezoneOffsetMin;
  final int? durationSec;

  final double startSoc;
  final double? endSoc;
  final double startOdoKm;
  final double? endOdoKm;
  final double? odoDistanceKm;
  final double? gpsDistanceKm;
  final double? dashKwh100km;
  final double? calcKwh100km;

  final String? driveMode;
  final String? acSetting;
  final int? passengers;
  final bool isRaining;
  final bool isHeavyTraffic;
  final bool isHilly;
  final bool hasAuxLoad;
  final String? notes;

  final String? startPhotoPath;
  final String? endPhotoPath;

  final String status;
  final String? qualityFlag;
  final int pointCount;
  final String syncStatus;
  final String? exportedAtUtc;

  static const Object _unset = Object();

  /// True if the trip has been exported and not modified since.
  bool get isExported =>
      syncStatus == 'EXPORTED' ||
      (exportedAtUtc != null && exportedAtUtc!.isNotEmpty);

  /// True if the trip passed all quality checks (`VALID`).
  bool get isValidQuality => qualityFlag == 'VALID';

  /// Individual quality flag tokens (e.g. `['SHORT_TRIP', 'GPS_GAP']`).
  List<String> get qualityFlags {
    final raw = qualityFlag;
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// Battery SoC consumed (`startSoc - endSoc`), or `null` if `endSoc` is unset.
  double? get deltaSoc => endSoc != null ? startSoc - endSoc! : null;

  Trip copyWith({
    String? tripId,
    String? schemaVersion,
    String? appVersion,
    String? deviceModel,
    String? driverId,
    String? vehicleId,
    String? startTimeUtc,
    Object? endTimeUtc = _unset,
    int? timezoneOffsetMin,
    Object? durationSec = _unset,
    double? startSoc,
    Object? endSoc = _unset,
    double? startOdoKm,
    Object? endOdoKm = _unset,
    Object? odoDistanceKm = _unset,
    Object? gpsDistanceKm = _unset,
    Object? dashKwh100km = _unset,
    Object? calcKwh100km = _unset,
    Object? driveMode = _unset,
    Object? acSetting = _unset,
    Object? passengers = _unset,
    bool? isRaining,
    bool? isHeavyTraffic,
    bool? isHilly,
    bool? hasAuxLoad,
    Object? notes = _unset,
    Object? startPhotoPath = _unset,
    Object? endPhotoPath = _unset,
    String? status,
    Object? qualityFlag = _unset,
    int? pointCount,
    String? syncStatus,
    Object? exportedAtUtc = _unset,
  }) {
    return Trip(
      tripId: tripId ?? this.tripId,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      appVersion: appVersion ?? this.appVersion,
      deviceModel: deviceModel ?? this.deviceModel,
      driverId: driverId ?? this.driverId,
      vehicleId: vehicleId ?? this.vehicleId,
      startTimeUtc: startTimeUtc ?? this.startTimeUtc,
      endTimeUtc: identical(endTimeUtc, _unset)
          ? this.endTimeUtc
          : endTimeUtc as String?,
      timezoneOffsetMin: timezoneOffsetMin ?? this.timezoneOffsetMin,
      durationSec: identical(durationSec, _unset)
          ? this.durationSec
          : durationSec as int?,
      startSoc: startSoc ?? this.startSoc,
      endSoc: identical(endSoc, _unset) ? this.endSoc : endSoc as double?,
      startOdoKm: startOdoKm ?? this.startOdoKm,
      endOdoKm:
          identical(endOdoKm, _unset) ? this.endOdoKm : endOdoKm as double?,
      odoDistanceKm: identical(odoDistanceKm, _unset)
          ? this.odoDistanceKm
          : odoDistanceKm as double?,
      gpsDistanceKm: identical(gpsDistanceKm, _unset)
          ? this.gpsDistanceKm
          : gpsDistanceKm as double?,
      dashKwh100km: identical(dashKwh100km, _unset)
          ? this.dashKwh100km
          : dashKwh100km as double?,
      calcKwh100km: identical(calcKwh100km, _unset)
          ? this.calcKwh100km
          : calcKwh100km as double?,
      driveMode:
          identical(driveMode, _unset) ? this.driveMode : driveMode as String?,
      acSetting:
          identical(acSetting, _unset) ? this.acSetting : acSetting as String?,
      passengers: identical(passengers, _unset)
          ? this.passengers
          : passengers as int?,
      isRaining: isRaining ?? this.isRaining,
      isHeavyTraffic: isHeavyTraffic ?? this.isHeavyTraffic,
      isHilly: isHilly ?? this.isHilly,
      hasAuxLoad: hasAuxLoad ?? this.hasAuxLoad,
      notes: identical(notes, _unset) ? this.notes : notes as String?,
      startPhotoPath: identical(startPhotoPath, _unset)
          ? this.startPhotoPath
          : startPhotoPath as String?,
      endPhotoPath: identical(endPhotoPath, _unset)
          ? this.endPhotoPath
          : endPhotoPath as String?,
      status: status ?? this.status,
      qualityFlag: identical(qualityFlag, _unset)
          ? this.qualityFlag
          : qualityFlag as String?,
      pointCount: pointCount ?? this.pointCount,
      syncStatus: syncStatus ?? this.syncStatus,
      exportedAtUtc: identical(exportedAtUtc, _unset)
          ? this.exportedAtUtc
          : exportedAtUtc as String?,
    );
  }

  Map<String, Object?> toMap() => {
        'trip_id': tripId,
        'schema_version': schemaVersion,
        'app_version': appVersion,
        'device_model': deviceModel,
        'driver_id': driverId,
        'vehicle_id': vehicleId,
        'start_time_utc': startTimeUtc,
        'end_time_utc': endTimeUtc,
        'timezone_offset_min': timezoneOffsetMin,
        'duration_sec': durationSec,
        'start_soc': startSoc,
        'end_soc': endSoc,
        'start_odo_km': startOdoKm,
        'end_odo_km': endOdoKm,
        'odo_distance_km': odoDistanceKm,
        'gps_distance_km': gpsDistanceKm,
        'dash_kwh_100km': dashKwh100km,
        'calc_kwh_100km': calcKwh100km,
        'drive_mode': driveMode,
        'ac_setting': acSetting,
        'passengers': passengers,
        'is_raining': isRaining ? 1 : 0,
        'is_heavy_traffic': isHeavyTraffic ? 1 : 0,
        'is_hilly': isHilly ? 1 : 0,
        'has_aux_load': hasAuxLoad ? 1 : 0,
        'notes': notes,
        'start_photo_path': startPhotoPath,
        'end_photo_path': endPhotoPath,
        'status': status,
        'quality_flag': qualityFlag,
        'point_count': pointCount,
        'sync_status': syncStatus,
        'exported_at_utc': exportedAtUtc,
      };

  factory Trip.fromMap(Map<String, Object?> map) => Trip(
        tripId: map['trip_id'] as String,
        schemaVersion: map['schema_version'] as String? ?? '1.0',
        appVersion: map['app_version'] as String,
        deviceModel: map['device_model'] as String,
        driverId: map['driver_id'] as String,
        vehicleId: map['vehicle_id'] as String,
        startTimeUtc: map['start_time_utc'] as String,
        endTimeUtc: map['end_time_utc'] as String?,
        timezoneOffsetMin: (map['timezone_offset_min'] as num).toInt(),
        durationSec: (map['duration_sec'] as num?)?.toInt(),
        startSoc: (map['start_soc'] as num).toDouble(),
        endSoc: (map['end_soc'] as num?)?.toDouble(),
        startOdoKm: (map['start_odo_km'] as num).toDouble(),
        endOdoKm: (map['end_odo_km'] as num?)?.toDouble(),
        odoDistanceKm: (map['odo_distance_km'] as num?)?.toDouble(),
        gpsDistanceKm: (map['gps_distance_km'] as num?)?.toDouble(),
        dashKwh100km: (map['dash_kwh_100km'] as num?)?.toDouble(),
        calcKwh100km: (map['calc_kwh_100km'] as num?)?.toDouble(),
        driveMode: map['drive_mode'] as String?,
        acSetting: map['ac_setting'] as String?,
        passengers: (map['passengers'] as num?)?.toInt(),
        isRaining: ((map['is_raining'] as num?)?.toInt() ?? 0) == 1,
        isHeavyTraffic: ((map['is_heavy_traffic'] as num?)?.toInt() ?? 0) == 1,
        isHilly: ((map['is_hilly'] as num?)?.toInt() ?? 0) == 1,
        hasAuxLoad: ((map['has_aux_load'] as num?)?.toInt() ?? 0) == 1,
        notes: map['notes'] as String?,
        startPhotoPath: map['start_photo_path'] as String?,
        endPhotoPath: map['end_photo_path'] as String?,
        status: map['status'] as String,
        qualityFlag: map['quality_flag'] as String?,
        pointCount: (map['point_count'] as num?)?.toInt() ?? 0,
        syncStatus: map['sync_status'] as String? ?? 'PENDING',
        exportedAtUtc: map['exported_at_utc'] as String?,
      );
}
