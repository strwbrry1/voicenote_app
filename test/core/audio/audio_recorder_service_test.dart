import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:voicenote_app/core/audio/audio_recorder_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AudioRecorderService', () {
    late AudioRecorderService recorderService;
    late Directory testDirectory;

    setUp(() async {
      recorderService = AudioRecorderService();

      testDirectory = await Directory.systemTemp.createTemp('voicenote_test_');
    });

    tearDown(() async {
      if (await testDirectory.exists()) {
        await testDirectory.delete(recursive: true);
      }
    });

    test('deleteRecording удаляет существующий аудиофайл', () async {
      final file = File('${testDirectory.path}/test_recording.wav');

      await file.writeAsBytes([1, 2, 3, 4, 5]);

      expect(await file.exists(), isTrue);

      await recorderService.deleteRecording(file.path);

      expect(await file.exists(), isFalse);
    });

    test('deleteRecording не вызывает ошибку, если файл отсутствует', () async {
      final file = File('${testDirectory.path}/missing.wav');

      expect(await file.exists(), isFalse);

      await expectLater(recorderService.deleteRecording(file.path), completes);
    });
  });
}
