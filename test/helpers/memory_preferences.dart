import 'package:oho/data/services/preferences.dart';

class MemoryPreferences implements PreferencesStore {
  final values = <String, List<String>>{};

  @override
  Future<List<String>?> getStringList(String key) async => values[key];

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = List.of(value);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
