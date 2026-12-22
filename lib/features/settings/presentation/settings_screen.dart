import 'package:flutter/material.dart';

import '../domain/app_settings.dart';
import '../data/settings_repository.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final SettingsRepository _repository = SettingsRepository();

  AppSettings _settings = const AppSettings();

  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await _repository.getSettings();

      if (!mounted) return;

      setState(() {
        _settings = settings;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка загрузки настроек: $error')),
      );
    }
  }

  Future<void> _updateSettings(AppSettings newSettings) async {
    final previousSettings = _settings;

    setState(() {
      _settings = newSettings;
      _isSaving = true;
    });

    try {
      await _repository.saveSettings(newSettings);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _settings = previousSettings;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сохранить настройки: $error')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки'), centerTitle: true),

      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
                  child: Text(
                    'Хранение данных',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                ),

                SwitchListTile(
                  title: const Text('Сохранять аудиозаписи'),
                  subtitle: const Text(
                    'Оставлять исходные голосовые записи на устройстве.',
                  ),
                  value: _settings.saveAudio,
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          _updateSettings(_settings.copyWith(saveAudio: value));
                        },
                ),

                const Divider(),

                SwitchListTile(
                  title: const Text('Автоматически сохранять расшифровки'),
                  subtitle: const Text(
                    'Добавлять результаты распознавания в историю '
                    'без дополнительного подтверждения.',
                  ),
                  value: _settings.autoSave,
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          _updateSettings(_settings.copyWith(autoSave: value));
                        },
                ),

                const Divider(),

                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Все данные хранятся локально на устройстве. '
                    'Передача аудиозаписей на сервер не выполняется.',
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ),
              ],
            ),
    );
  }
}
