import 'package:oho/data/stores/preferences_store.dart';

class MemoryPreferences implements PreferencesStore {
  final values = <String, List<String>>{};
  final strings = <String, String>{};

  @override
  Future<String?> getString(String key) async => strings[key];

  @override
  Future<void> setString(String key, String value) async {
    strings[key] = value;
  }

  @override
  Future<List<String>?> getStringList(String key) async => values[key];

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = List.of(value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
