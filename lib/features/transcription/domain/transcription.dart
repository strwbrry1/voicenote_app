class Transcription {
  final int? id;
  final String text;
  final DateTime createdAt;
  final String sourceType;
  final int durationMs;
  final String languageCode;
  final String status;
  final String? audioPath;

  Transcription({
    this.id,
    required this.text,
    required this.createdAt,
    required this.sourceType,
    required this.durationMs,
    this.languageCode = 'ru-RU',
    this.status = 'completed',
    this.audioPath,
  });

  factory Transcription.fromMap(Map<String, dynamic> map) {
    return Transcription(
      id: map['id'] as int,
      text: map['transcript_text'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      sourceType: map['source_type'] as String,
      durationMs: map['duration_ms'] as int,
      languageCode: map['language_code'] as String,
      status: map['status'] as String,
      audioPath: map['audio_path'] as String?,
    );
  }
}
