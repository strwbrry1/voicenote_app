import 'dart:io';

import 'package:file_picker/file_picker.dart';

class AudioImportService {
  /// Открывает файловый менеджер Android
  /// и возвращает путь к выбранному WAV-файлу.
  ///
  /// Возвращает null, если пользователь отменил выбор.
  Future<String?> pickWavFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wav'],
      allowMultiple: false,
      withData: false,
    );

    if (result == null || result.files.isEmpty) {
      return null;
    }

    final selectedFile = result.files.single;

    if (selectedFile.extension?.toLowerCase() != 'wav') {
      throw Exception('Поддерживаются только WAV-файлы.');
    }

    final path = selectedFile.path;

    if (path == null || path.isEmpty) {
      throw Exception('Не удалось получить путь к аудиофайлу.');
    }

    final file = File(path);

    if (!await file.exists()) {
      throw Exception('Выбранный аудиофайл не найден.');
    }

    return path;
  }
}
