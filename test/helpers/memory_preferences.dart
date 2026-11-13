import 'package:oho/data/stores/preferences_store.dart';

/// In-memory replacement for the external preferences backend.
class MemoryPreferences implements PreferencesStore {
  final values = <String, List<String>>{};
  final strings = <String, String>{};
  final bools = <String, bool>{};

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async => {
    for (final entry in {...values, ...strings, ...bools}.entries)
      if (allowList == null || allowList.contains(entry.key))
        entry.key: entry.value is List<String>
            ? List<String>.of(entry.value as List<String>)
            : entry.value,
  };

  @override
  Future<void> remove(String key) async {
    values.remove(key);
    strings.remove(key);
    bools.remove(key);
  }

  @override
  Future<void> replaceAllowed(
    Map<String, Object?> replacement,
    Set<String> keys,
  ) async {
    for (final key in keys) {
      await remove(key);
      final value = replacement[key];
      if (value is String) {
        await setString(key, value);
      } else if (value is bool) {
        await setBool(key, value);
      } else if (value is List) {
        await setStringList(key, value.cast<String>());
      } else if (value != null) {
        throw FormatException('Unsupported preference type: $key');
      }
    }
  }

  @override
  Future<String?> getString(String key) async => strings[key];

  @override
  Future<void> setString(String key, String value) async {
    await remove(key);
    strings[key] = value;
  }

  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] == null ? null : List.of(values[key]!);

  @override
  Future<void> setStringList(String key, List<String> value) async {
    await remove(key);
    values[key] = List.of(value);
  }

  @override
  Future<bool?> getBool(String key) async => bools[key];

  @override
  Future<void> setBool(String key, bool value) async {
    await remove(key);
    bools[key] = value;
  }
}
