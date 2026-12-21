import 'package:sqflite/sqflite.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/models/vehicle.dart';

class VehicleRepository {
  VehicleRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<List<Vehicle>> getAll() async {
    final db = await _dbHelper.database;
    final rows = await db.query('vehicles', orderBy: 'brand ASC, model ASC');
    return rows.map(Vehicle.fromMap).toList();
  }

  Future<Vehicle?> getById(String vehicleId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'vehicles',
      where: 'vehicle_id = ?',
      whereArgs: [vehicleId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Vehicle.fromMap(rows.first);
  }

  Future<void> upsert(Vehicle vehicle) async {
    final db = await _dbHelper.database;
    await db.insert(
      'vehicles',
      vehicle.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
