import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:evsense/core/constants/default_vehicle.dart';

/// Singleton SQLite helper for `evsense.db` (Schema v1.0).
///
/// Follows Android Hard Rules:
/// - `PRAGMA foreign_keys = ON;` in `onConfigure`
/// - `PRAGMA busy_timeout = 5000;` via `rawQuery` in `onConfigure`
/// - `PRAGMA journal_mode = WAL;` via `rawQuery` (never `execute`)
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const String databaseName = 'evsense.db';
  static const int databaseVersion = 1;

  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null && existing.isOpen) {
      return existing;
    }
    _database = await _openDatabase();
    return _database!;
  }

  Future<Database> _openDatabase() async {
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, databaseName);

    return openDatabase(
      dbPath,
      version: databaseVersion,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onOpen: _onOpen,
    );
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
    await db.rawQuery('PRAGMA busy_timeout = 5000;');
  }

  Future<void> _onOpen(Database db) async {
    await db.rawQuery('PRAGMA journal_mode = WAL;');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE vehicles (
        vehicle_id TEXT PRIMARY KEY,
        brand TEXT NOT NULL,
        model TEXT NOT NULL,
        model_year INTEGER NOT NULL,
        battery_type TEXT,
        battery_kwh REAL NOT NULL,
        motor_hp INTEGER,
        rated_range_km REAL,
        range_standard TEXT,
        dc_max_kw REAL,
        curb_weight_kg REAL
      );
    ''');

    await db.execute('''
      CREATE TABLE drivers (
        driver_id TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        created_at_utc TEXT NOT NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE trips (
        trip_id TEXT PRIMARY KEY,
        schema_version TEXT NOT NULL DEFAULT '1.0',
        app_version TEXT NOT NULL,
        device_model TEXT NOT NULL,
        driver_id TEXT NOT NULL,
        vehicle_id TEXT NOT NULL,
        start_time_utc TEXT NOT NULL,
        end_time_utc TEXT,
        timezone_offset_min INTEGER NOT NULL,
        duration_sec INTEGER,
        start_soc REAL NOT NULL,
        end_soc REAL,
        start_odo_km REAL NOT NULL,
        end_odo_km REAL,
        odo_distance_km REAL,
        gps_distance_km REAL,
        dash_kwh_100km REAL,
        calc_kwh_100km REAL,
        drive_mode TEXT,
        ac_setting TEXT,
        passengers INTEGER,
        is_raining INTEGER DEFAULT 0,
        is_heavy_traffic INTEGER DEFAULT 0,
        is_hilly INTEGER DEFAULT 0,
        has_aux_load INTEGER DEFAULT 0,
        notes TEXT,
        start_photo_path TEXT,
        end_photo_path TEXT,
        status TEXT NOT NULL,
        quality_flag TEXT,
        point_count INTEGER DEFAULT 0,
        sync_status TEXT NOT NULL DEFAULT 'PENDING',
        exported_at_utc TEXT,
        FOREIGN KEY (driver_id) REFERENCES drivers(driver_id),
        FOREIGN KEY (vehicle_id) REFERENCES vehicles(vehicle_id)
      );
    ''');

    await db.execute('''
      CREATE TABLE telemetry_points (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trip_id TEXT NOT NULL,
        timestamp_utc_ms INTEGER NOT NULL,
        elapsed_sec INTEGER NOT NULL,
        lat REAL,
        lon REAL,
        speed_ms REAL,
        bearing_deg REAL,
        altitude_m REAL,
        accuracy_m REAL,
        speed_accuracy_ms REAL,
        user_ax REAL,
        user_ay REAL,
        user_az REAL,
        accel_mag_rms REAL,
        gps_provider_status TEXT,
        FOREIGN KEY (trip_id) REFERENCES trips(trip_id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE INDEX idx_telemetry_trip_time
      ON telemetry_points(trip_id, timestamp_utc_ms);
    ''');

    await _seedDefaultData(db);
  }

  Future<void> _seedDefaultData(Database db) async {
    await db.insert(
      'vehicles',
      DefaultSeedData.omodaC5Ev2026MaxPlus.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    await db.insert(
      'drivers',
      DefaultSeedData.defaultDriver(DateTime.now().toUtc()).toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Diagnostics helper for Phase 0 verification (journal mode, foreign keys, counts).
  Future<DatabaseDiagnostics> readDiagnostics() async {
    final db = await database;
    final journalResult = await db.rawQuery('PRAGMA journal_mode;');
    final fkResult = await db.rawQuery('PRAGMA foreign_keys;');
    final busyResult = await db.rawQuery('PRAGMA busy_timeout;');
    final vehicleRows = await db.query('vehicles');
    final driverRows = await db.query('drivers');
    final tripCount = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM trips;'),
        ) ??
        0;

    return DatabaseDiagnostics(
      path: db.path,
      journalMode: journalResult.first.values.first?.toString() ?? 'unknown',
      foreignKeysEnabled: (fkResult.first.values.first as num?)?.toInt() == 1,
      busyTimeoutMs: (busyResult.first.values.first as num?)?.toInt() ?? 0,
      vehicleCount: vehicleRows.length,
      driverCount: driverRows.length,
      tripCount: tripCount,
    );
  }

  Future<void> close() async {
    final db = _database;
    if (db != null && db.isOpen) {
      await db.close();
    }
    _database = null;
  }
}

class DatabaseDiagnostics {
  const DatabaseDiagnostics({
    required this.path,
    required this.journalMode,
    required this.foreignKeysEnabled,
    required this.busyTimeoutMs,
    required this.vehicleCount,
    required this.driverCount,
    required this.tripCount,
  });

  final String path;
  final String journalMode;
  final bool foreignKeysEnabled;
  final int busyTimeoutMs;
  final int vehicleCount;
  final int driverCount;
  final int tripCount;
}
