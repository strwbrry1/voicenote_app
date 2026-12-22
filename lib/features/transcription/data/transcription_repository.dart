import '../../../core/database/app_database.dart';
import '../domain/transcription.dart';

class TranscriptionRepository {
  final AppDatabase _database = AppDatabase.instance;

  Future<int> addTranscription({
    required String text,
    required String sourceType,
    required int durationMs,
    String? audioPath,
  }) async {
    final db = await _database.database;

    return db.insert('transcriptions', {
      'transcript_text': text,
      'created_at': DateTime.now().toIso8601String(),
      'source_type': sourceType,
      'duration_ms': durationMs,
      'language_code': 'ru-RU',
      'status': 'completed',
      'audio_path': audioPath,
    });
  }

  Future<List<Transcription>> getAllTranscriptions() async {
    final db = await _database.database;

    final result = await db.query('transcriptions', orderBy: 'created_at DESC');

    return result.map((item) => Transcription.fromMap(item)).toList();
  }

  Future<void> updateTranscription({
    required int id,
    required String text,
  }) async {
    final db = await _database.database;

    await db.update(
      'transcriptions',
      {'transcript_text': text},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteTranscription(int id) async {
    final db = await _database.database;

    await db.delete('transcriptions', where: 'id = ?', whereArgs: [id]);
  }
}
