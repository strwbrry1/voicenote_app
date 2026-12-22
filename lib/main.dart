import 'dart:async';

import 'package:flutter/material.dart';

import 'core/asr/sherpa_onnx_engine.dart';
import 'core/audio/audio_recorder_service.dart';
import 'core/audio/audio_import_service.dart';

import 'features/transcription/domain/transcription.dart';
import 'features/transcription/data/transcription_repository.dart';
import 'features/history/presentation/history_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceNoteApp());
}

class VoiceNoteApp extends StatelessWidget {
  const VoiceNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'VoiceNote',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const RecordingScreen(),
    );
  }
}

class RecordingScreen extends StatefulWidget {
  const RecordingScreen({super.key});

  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends State<RecordingScreen> {
  final SherpaOnnxEngine _engine = SherpaOnnxEngine();
  final AudioRecorderService _recorder = AudioRecorderService();
  final AudioImportService _audioImportService = AudioImportService();

  final TranscriptionRepository _repository = TranscriptionRepository();

  final TextEditingController _textController = TextEditingController();

  bool _isRecording = false;
  bool _isProcessing = false;
  bool _hasUnsavedChanges = false;

  String _status = 'Нажмите кнопку, чтобы начать запись.';
  String? _errorMessage;

  int? _currentTranscriptionId;

  DateTime? _recordingStartedAt;

  // ============================================================
  // ЗАПИСЬ С МИКРОФОНА
  // ============================================================

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      await _stopAndRecognize();
    } else {
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    setState(() {
      _errorMessage = null;
      _status = 'Запрос доступа к микрофону...';
    });

    try {
      await _recorder.startRecording();

      if (!mounted) return;

      setState(() {
        _isRecording = true;
        _recordingStartedAt = DateTime.now();

        _textController.clear();
        _currentTranscriptionId = null;
        _hasUnsavedChanges = false;

        _status = 'Идёт запись...';
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _status = 'Не удалось начать запись.';
        _errorMessage = error.toString();
      });
    }
  }

  Future<void> _stopAndRecognize() async {
    setState(() {
      _isRecording = false;
      _isProcessing = true;
      _errorMessage = null;
      _status = 'Остановка записи...';
    });

    String? audioPath;

    try {
      audioPath = await _recorder.stopRecording();

      final durationMs = _recordingStartedAt == null
          ? 0
          : DateTime.now().difference(_recordingStartedAt!).inMilliseconds;

      if (!mounted) return;

      setState(() {
        _status = 'Распознавание речи...';
      });

      final result = await _engine.recognizeFile(audioPath);

      if (!mounted) return;

      _textController.text = result;

      if (result.trim().isEmpty) {
        setState(() {
          _status = 'Речь не обнаружена.';
        });
        return;
      }

      try {
        final id = await _repository.addTranscription(
          text: result,
          sourceType: 'recording',
          durationMs: durationMs,
        );

        if (!mounted) return;

        setState(() {
          _currentTranscriptionId = id;
          _hasUnsavedChanges = false;
          _status = 'Распознавание завершено. Сохранено в истории.';
        });
      } catch (error) {
        if (!mounted) return;

        setState(() {
          _currentTranscriptionId = null;
          _hasUnsavedChanges = true;
          _status = 'Распознавание завершено, но сохранение не удалось.';
          _errorMessage = error.toString();
        });
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _status = 'Ошибка обработки аудио.';
        _errorMessage = error.toString();
      });
    } finally {
      // Удаляем временный аудиофайл, созданный рекордером.
      if (audioPath != null) {
        try {
          await _recorder.deleteRecording(audioPath);
        } catch (error) {
          debugPrint('Ошибка удаления аудио: $error');
        }
      }

      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  // ============================================================
  // ИМПОРТ АУДИОФАЙЛА
  // ============================================================

  Future<bool> _confirmDiscardUnsavedChanges() async {
    if (!_hasUnsavedChanges) {
      return true;
    }

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Несохранённые изменения'),
          content: const Text(
            'Текущий текст содержит несохранённые изменения. '
            'Импортированный текст заменит его. Продолжить?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Продолжить'),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }

  Future<void> _importAudio() async {
    if (_isRecording || _isProcessing) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
      _status = 'Выбор аудиофайла...';
    });

    try {
      // Открываем файловый менеджер Android.
      final audioPath = await _audioImportService.pickWavFile();

      if (!mounted) return;

      // Пользователь отменил выбор.
      if (audioPath == null) {
        setState(() {
          _status = 'Импорт отменён.';
        });
        return;
      }

      setState(() {
        _status = 'Распознавание аудиофайла...';
      });

      // Используем уже существующий метод SherpaOnnxEngine.
      final result = await _engine.recognizeFile(audioPath);

      if (!mounted) return;

      if (result.trim().isEmpty) {
        setState(() {
          _status = 'Не удалось распознать речь в аудиофайле.';
        });
        return;
      }

      // Проверяем, можно ли заменить текущий текст.
      final canReplace = await _confirmDiscardUnsavedChanges();

      if (!mounted) return;

      if (!canReplace) {
        setState(() {
          _status = 'Импорт отменён. Текущий текст сохранён.';
        });
        return;
      }

      // Выводим результат в текстовое поле.
      _textController.text = result;

      // Автоматически сохраняем расшифровку в истории.
      try {
        final id = await _repository.addTranscription(
          text: result,
          sourceType: 'import',
          durationMs: 0,
        );

        if (!mounted) return;

        setState(() {
          _currentTranscriptionId = id;
          _hasUnsavedChanges = false;
          _status = 'Импорт завершён. Расшифровка сохранена в истории.';
          _errorMessage = null;
        });
      } catch (error) {
        if (!mounted) return;

        setState(() {
          _currentTranscriptionId = null;
          _hasUnsavedChanges = true;
          _status = 'Распознавание завершено, но сохранение не удалось.';
          _errorMessage = error.toString();
        });
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _status = 'Ошибка импорта или распознавания аудио.';
        _errorMessage = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  // ============================================================
  // РЕДАКТИРОВАНИЕ И СОХРАНЕНИЕ ТЕКСТА
  // ============================================================

  void _onTextChanged(String value) {
    setState(() {
      _hasUnsavedChanges = true;
    });
  }

  Future<void> _saveCurrentText() async {
    final text = _textController.text.trim();

    if (text.isEmpty || !_hasUnsavedChanges) return;

    try {
      if (_currentTranscriptionId != null) {
        await _repository.updateTranscription(
          id: _currentTranscriptionId!,
          text: text,
        );
      } else {
        _currentTranscriptionId = await _repository.addTranscription(
          text: text,
          sourceType: 'manual',
          durationMs: 0,
        );
      }

      if (!mounted) return;

      setState(() {
        _hasUnsavedChanges = false;
        _status = 'Изменения сохранены.';
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _status = 'Не удалось сохранить изменения.';
        _errorMessage = error.toString();
      });
    }
  }

  // ============================================================
  // ИСТОРИЯ
  // ============================================================

  Future<void> _openHistory() async {
    final selected = await Navigator.push<Transcription>(
      context,
      MaterialPageRoute(builder: (_) => HistoryScreen(repository: _repository)),
    );

    if (selected == null || !mounted) return;

    setState(() {
      _textController.text = selected.text;
      _currentTranscriptionId = selected.id;
      _hasUnsavedChanges = false;
      _status = 'Запись загружена из истории.';
      _errorMessage = null;
    });
  }

  // ============================================================
  // ОСВОБОЖДЕНИЕ РЕСУРСОВ
  // ============================================================

  @override
  void dispose() {
    _textController.dispose();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  // ============================================================
  // ИНТЕРФЕЙС
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Голос в текст'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Сохранить изменения',
            onPressed: _hasUnsavedChanges && !_isProcessing && !_isRecording
                ? _saveCurrentText
                : null,
            icon: const Icon(Icons.save_outlined),
          ),

          // Кнопка импорта WAV.
          IconButton(
            tooltip: 'Импортировать WAV',
            onPressed: _isProcessing || _isRecording ? null : _importAudio,
            icon: const Icon(Icons.folder_open),
          ),

          IconButton(
            tooltip: 'История',
            onPressed: _isProcessing || _isRecording ? null : _openHistory,
            icon: const Icon(Icons.history),
          ),
        ],
      ),

      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_status, style: Theme.of(context).textTheme.titleMedium),

              const SizedBox(height: 16),

              Expanded(
                child: TextField(
                  controller: _textController,
                  onChanged: _onTextChanged,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  readOnly: _isRecording || _isProcessing,
                  textAlignVertical: TextAlignVertical.top,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    hintText: 'Здесь появится распознанный текст...',
                    labelText: 'Расшифровка',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.all(16),
                  ),
                ),
              ),

              if (_isProcessing) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],

              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],

              const SizedBox(height: 20),

              SizedBox(
                height: 64,
                child: FilledButton.icon(
                  onPressed: _isProcessing ? null : _toggleRecording,
                  style: FilledButton.styleFrom(
                    backgroundColor: _isRecording ? Colors.red : Colors.blue,
                  ),
                  icon: Icon(
                    _isProcessing
                        ? Icons.hourglass_top
                        : _isRecording
                        ? Icons.stop
                        : Icons.mic,
                  ),
                  label: Text(
                    _isProcessing
                        ? 'Обработка...'
                        : _isRecording
                        ? 'Остановить запись'
                        : 'Начать запись',
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
