import 'package:shared_preferences/shared_preferences.dart';

/// Non-relational preferences, isolated from business and presentation code.
class PreferencesRepository {
  PreferencesRepository([SharedPreferencesAsync? storage])
    : _storage = storage ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _storage;
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) =>
      _storage.getAll(allowList: allowList);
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
