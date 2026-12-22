class AppSettings {
  final bool saveAudio;
  final bool autoSave;

  const AppSettings({this.saveAudio = false, this.autoSave = true});

  AppSettings copyWith({bool? saveAudio, bool? autoSave}) {
    return AppSettings(
      saveAudio: saveAudio ?? this.saveAudio,
      autoSave: autoSave ?? this.autoSave,
    );
  }

  factory AppSettings.fromMap(Map<String, dynamic> map) {
    return AppSettings(
      saveAudio: map['save_audio'] == 1,
      autoSave: map['auto_save'] == 1,
    );
  }

  Map<String, dynamic> toMap() {
    return {'save_audio': saveAudio ? 1 : 0, 'auto_save': autoSave ? 1 : 0};
  }
}
