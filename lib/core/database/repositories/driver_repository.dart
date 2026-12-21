import 'package:sqflite/sqflite.dart';
import 'package:evsense/core/database/database_helper.dart';
import 'package:evsense/core/database/models/driver.dart';

class DriverRepository {
  DriverRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<List<Driver>> getAll() async {
    final db = await _dbHelper.database;
    final rows = await db.query('drivers', orderBy: 'driver_id ASC');
    return rows.map(Driver.fromMap).toList();
  }

  Future<Driver?> getById(String driverId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'drivers',
      where: 'driver_id = ?',
      whereArgs: [driverId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Driver.fromMap(rows.first);
  }

  Future<void> upsert(Driver driver) async {
    final db = await _dbHelper.database;
    await db.insert(
      'drivers',
      driver.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
