import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  Database? _database;

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    final databasesPath = await getDatabasesPath();
    final path = '$databasesPath/voicenote.db';

    _database = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE transcriptions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            transcript_text TEXT NOT NULL,
            created_at TEXT NOT NULL,
            source_type TEXT NOT NULL,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            language_code TEXT NOT NULL DEFAULT 'ru-RU',
            status TEXT NOT NULL DEFAULT 'completed'
          )
        ''');
      },
    );

    return _database!;
  }
}
