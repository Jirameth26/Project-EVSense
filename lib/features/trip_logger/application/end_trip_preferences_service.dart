import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted 1-Tap Chip selections for the End-Trip form.
///
/// Persists only the 3 recurring trip-setup categories:
/// - Drive mode (default: `ECO`)
/// - AC setting (default: `NORMAL` / `ปกติ (22–24°C)`)
/// - Passengers (default: `3`)
///
/// Environment conditions are intentionally NOT persisted so every new trip
/// starts cleanly on `ปกติ`.
class EndTripChipPrefs {
  const EndTripChipPrefs({
    this.driveMode = defaultDriveMode,
    this.acSetting = defaultAcSetting,
    this.passengers = defaultPassengers,
  });

  static const String defaultDriveMode = 'ECO';
  static const String defaultAcSetting = 'NORMAL';
  static const int defaultPassengers = 3;

  final String driveMode;
  final String acSetting;
  final int passengers;
}

final endTripPreferencesServiceProvider = Provider<EndTripPreferencesService>(
  (ref) => const EndTripPreferencesService(),
);

class EndTripPreferencesService {
  const EndTripPreferencesService();

  static const String _keyDriveMode = 'evsense_end_drive_mode';
  static const String _keyAcSetting = 'evsense_end_ac_setting';
  static const String _keyPassengers = 'evsense_end_passengers';

  Future<EndTripChipPrefs> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return EndTripChipPrefs(
        driveMode:
            prefs.getString(_keyDriveMode) ?? EndTripChipPrefs.defaultDriveMode,
        acSetting:
            prefs.getString(_keyAcSetting) ?? EndTripChipPrefs.defaultAcSetting,
        passengers:
            prefs.getInt(_keyPassengers) ?? EndTripChipPrefs.defaultPassengers,
      );
    } catch (_) {
      return const EndTripChipPrefs();
    }
  }

  Future<void> save(EndTripChipPrefs values) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyDriveMode, values.driveMode);
      await prefs.setString(_keyAcSetting, values.acSetting);
      await prefs.setInt(_keyPassengers, values.passengers);
    } catch (_) {
      // Best-effort persistence.
    }
  }
}
