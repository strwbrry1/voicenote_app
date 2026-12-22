import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class AudioRecorderService {
  late final AudioRecorder _recorder = AudioRecorder();

  Future<String> startRecording() async {
    final hasPermission = await _recorder.hasPermission();

    if (!hasPermission) {
      throw Exception('Нет доступа к микрофону.');
    }

    final directory = await getTemporaryDirectory();

    final recordingsDirectory = Directory(
      '${directory.path}/voice_note_recordings',
    );

    if (!await recordingsDirectory.exists()) {
      await recordingsDirectory.create(recursive: true);
    }

    final filePath =
        '${recordingsDirectory.path}/recording_${DateTime.now().millisecondsSinceEpoch}.wav';

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: filePath,
    );

    return filePath;
  }

  Future<String> stopRecording() async {
    final path = await _recorder.stop();

    if (path == null || path.isEmpty) {
      throw Exception('Не удалось сохранить аудиозапись.');
    }

    return path;
  }

  // Удаление временной аудиозаписи.
  Future<void> deleteRecording(String path) async {
    final file = File(path);

    if (await file.exists()) {
      await file.delete();
    }
  }

  // Перемещение аудиозаписи в постоянное хранилище.
  Future<String> keepRecording(String path) async {
    final sourceFile = File(path);

    if (!await sourceFile.exists()) {
      throw Exception('Аудиофайл не найден.');
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();

    final audioDirectory = Directory(
      '${documentsDirectory.path}/voice_note_audio',
    );

    if (!await audioDirectory.exists()) {
      await audioDirectory.create(recursive: true);
    }

    final fileName = path.split(Platform.pathSeparator).last;

    final destinationPath = '${audioDirectory.path}/$fileName';

    final destinationFile = await sourceFile.rename(destinationPath);

    return destinationFile.path;
  }

  Future<void> dispose() async {
    await _recorder.dispose();
  }
}
