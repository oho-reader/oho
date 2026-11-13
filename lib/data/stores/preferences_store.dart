import 'package:shared_preferences/shared_preferences.dart';

/// Non-relational preferences, isolated from business and presentation code.
class PreferencesStore {
  PreferencesStore([SharedPreferencesAsync? storage])
    : _storage = storage ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _storage;
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) =>
      _storage.getAll(allowList: allowList);
  Future<void> remove(String key) => _storage.remove(key);

  Future<void> replaceAllowed(
    Map<String, Object?> values,
    Set<String> keys,
  ) async {
    for (final key in keys) {
      final value = values[key];
      if (value == null) {
        await _storage.remove(key);
      } else if (value is String) {
        await _storage.setString(key, value);
      } else if (value is bool) {
        await _storage.setBool(key, value);
      } else if (value is List) {
        await _storage.setStringList(key, value.cast<String>());
      } else {
        throw FormatException('不支持的设置类型：$key');
      }
    }
  }

  Future<String?> getString(String key) => _storage.getString(key);
  Future<List<String>?> getStringList(String key) =>
      _storage.getStringList(key);
  Future<bool?> getBool(String key) => _storage.getBool(key);
  Future<void> setString(String key, String value) =>
      _storage.setString(key, value);
  Future<void> setStringList(String key, List<String> value) =>
      _storage.setStringList(key, value);
  Future<void> setBool(String key, bool value) => _storage.setBool(key, value);
}
