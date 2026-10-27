import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../preferences/reader_settings.dart';

/// Owns only the reader preference key, never clears unrelated preferences.
class ReaderSettingsStorage {
  ReaderSettingsStorage([SharedPreferencesAsync? preferences])
    : _preferences = preferences;

  static const key = 'reader.settings';
  SharedPreferencesAsync? _preferences;
  SharedPreferencesAsync get _storage =>
      _preferences ??= SharedPreferencesAsync();

  Future<ReaderSettings> read() async {
    final values = await _storage.getAll(allowList: {key});
    final raw = values[key];
    if (raw is! String) return const ReaderSettings();
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic>
          ? ReaderSettings.fromJson(json)
          : const ReaderSettings();
    } on FormatException {
      return const ReaderSettings();
    }
  }

  Future<void> write(ReaderSettings settings) =>
      _storage.setString(key, jsonEncode(settings.toJson()));
}
