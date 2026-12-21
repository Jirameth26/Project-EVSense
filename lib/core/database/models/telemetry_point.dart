class TelemetryPoint {
  const TelemetryPoint({
    this.id,
    required this.tripId,
    required this.timestampUtcMs,
    required this.elapsedSec,
    this.lat,
    this.lon,
    this.speedMs,
    this.bearingDeg,
    this.altitudeM,
    this.accuracyM,
    this.speedAccuracyMs,
    this.userAx,
    this.userAy,
    this.userAz,
    this.accelMagRms,
    this.gpsProviderStatus,
  });

  final int? id;
  final String tripId;
  final int timestampUtcMs;
  final int elapsedSec;
  final double? lat;
  final double? lon;
  final double? speedMs;
  final double? bearingDeg;
  final double? altitudeM;
  final double? accuracyM;
  final double? speedAccuracyMs;
  final double? userAx;
  final double? userAy;
  final double? userAz;
  final double? accelMagRms;
  final String? gpsProviderStatus;

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'trip_id': tripId,
        'timestamp_utc_ms': timestampUtcMs,
        'elapsed_sec': elapsedSec,
        'lat': lat,
        'lon': lon,
        'speed_ms': speedMs,
        'bearing_deg': bearingDeg,
        'altitude_m': altitudeM,
        'accuracy_m': accuracyM,
        'speed_accuracy_ms': speedAccuracyMs,
        'user_ax': userAx,
        'user_ay': userAy,
        'user_az': userAz,
        'accel_mag_rms': accelMagRms,
        'gps_provider_status': gpsProviderStatus,
      };

  factory TelemetryPoint.fromMap(Map<String, Object?> map) => TelemetryPoint(
        id: (map['id'] as num?)?.toInt(),
        tripId: map['trip_id'] as String,
        timestampUtcMs: (map['timestamp_utc_ms'] as num).toInt(),
        elapsedSec: (map['elapsed_sec'] as num).toInt(),
        lat: (map['lat'] as num?)?.toDouble(),
        lon: (map['lon'] as num?)?.toDouble(),
        speedMs: (map['speed_ms'] as num?)?.toDouble(),
        bearingDeg: (map['bearing_deg'] as num?)?.toDouble(),
        altitudeM: (map['altitude_m'] as num?)?.toDouble(),
        accuracyM: (map['accuracy_m'] as num?)?.toDouble(),
        speedAccuracyMs: (map['speed_accuracy_ms'] as num?)?.toDouble(),
        userAx: (map['user_ax'] as num?)?.toDouble(),
        userAy: (map['user_ay'] as num?)?.toDouble(),
        userAz: (map['user_az'] as num?)?.toDouble(),
        accelMagRms: (map['accel_mag_rms'] as num?)?.toDouble(),
        gpsProviderStatus: map['gps_provider_status'] as String?,
      );
}
