import '../../../core/database/app_database.dart';
import '../domain/app_settings.dart';

class SettingsRepository {
  final AppDatabase _database = AppDatabase.instance;

  Future<AppSettings> getSettings() async {
    final db = await _database.database;

    final result = await db.query(
      'app_settings',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );

    if (result.isEmpty) {
      return const AppSettings();
    }

    return AppSettings.fromMap(result.first);
  }

  Future<void> saveSettings(AppSettings settings) async {
    final db = await _database.database;

    await db.update(
      'app_settings',
      settings.toMap(),
      where: 'id = ?',
      whereArgs: [1],
    );
  }
}
