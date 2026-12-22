import 'package:flutter/material.dart';
import 'dart:io';

import '../../transcription/domain/transcription.dart';
import '../../transcription/data/transcription_repository.dart';

class HistoryScreen extends StatefulWidget {
  final TranscriptionRepository repository;

  const HistoryScreen({super.key, required this.repository});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<Transcription>> _historyFuture;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  void _loadHistory() {
    _historyFuture = widget.repository.getAllTranscriptions();
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();

    String twoDigits(int value) => value.toString().padLeft(2, '0');

    return '${twoDigits(local.day)}.'
        '${twoDigits(local.month)}.'
        '${local.year} '
        '${twoDigits(local.hour)}:'
        '${twoDigits(local.minute)}';
  }

  String _formatDuration(int milliseconds) {
    final seconds = (milliseconds / 1000).round();

    if (seconds < 60) {
      return '$seconds сек.';
    }

    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;

    return '$minutes мин. $remainingSeconds сек.';
  }

  Future<void> _deleteTranscription(Transcription item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удаление записи'),
        content: const Text('Удалить расшифровку и связанную аудиозапись?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed != true || item.id == null) return;

    await widget.repository.deleteTranscription(item.id!);

    // Удаляем связанный аудиофайл.
    if (item.audioPath != null) {
      try {
        final file = File(item.audioPath!);

        if (await file.exists()) {
          await file.delete();
        }
      } catch (error) {
        debugPrint('Ошибка удаления аудио: $error');
      }
    }

    if (!mounted) return;

    setState(_loadHistory);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('История расшифровок'),
        centerTitle: true,
      ),

      body: FutureBuilder<List<Transcription>>(
        future: _historyFuture,

        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(child: Text('Ошибка загрузки: ${snapshot.error}'));
          }

          final items = snapshot.data ?? [];

          if (items.isEmpty) {
            return const Center(
              child: Text('История пока пуста', style: TextStyle(fontSize: 16)),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,

            separatorBuilder: (_, _) => const Divider(),

            itemBuilder: (context, index) {
              final item = items[index];

              return ListTile(
                leading: const CircleAvatar(child: Icon(Icons.description)),

                title: Text(
                  item.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),

                subtitle: Text(
                  '${_formatDate(item.createdAt)}'
                  ' • ${_formatDuration(item.durationMs)}',
                ),

                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  color: Colors.red,
                  onPressed: () => _deleteTranscription(item),
                ),

                onTap: () {
                  Navigator.pop(context, item);
                },
              );
            },
          );
        },
      ),
    );
  }
}
