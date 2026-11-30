import 'package:oho/data/stores/preferences_store.dart';

/// In-memory backend adapter so tests exercise the real [PreferencesStore].
class InMemoryPreferencesBackend implements PreferencesBackend {
  final values = <String, List<String>>{};
  final strings = <String, String>{};
  final bools = <String, bool>{};

  Future<void> Function(String operation, String key)? onOperation;

  @override
  Future<Map<String, Object?>> getAll(Set<String> keys) async {
    final op = keys.length == 1 ? 'get' : 'getAll';
    for (final key in keys) {
      await onOperation?.call(op, key);
    }
    final result = <String, Object?>{};
    for (final key in keys) {
      if (values.containsKey(key)) {
        result[key] = List<String>.of(values[key]!);
      } else if (strings.containsKey(key)) {
        result[key] = strings[key];
      } else if (bools.containsKey(key)) {
        result[key] = bools[key];
      }
    }
    return result;
  }

  @override
  Future<void> set(String key, Object? value) async {
    await onOperation?.call(value == null ? 'remove' : 'set', key);
    values.remove(key);
    strings.remove(key);
    bools.remove(key);
    if (value is String) {
      strings[key] = value;
    } else if (value is bool) {
      bools[key] = value;
    } else if (value is List<String>) {
      values[key] = List<String>.of(value);
    } else if (value != null) {
      throw FormatException('Unsupported preference type: $key');
    }
  }
}

/// Real [PreferencesStore] backed by [InMemoryPreferencesBackend].
class MemoryPreferences extends PreferencesStore {
  MemoryPreferences._(this.backend) : super.withBackend(backend);

  factory MemoryPreferences({
    InMemoryPreferencesBackend? backend,
    Future<void> Function(String operation, String key)? onOperation,
  }) {
    final adapter = backend ?? InMemoryPreferencesBackend();
    if (onOperation != null) adapter.onOperation = onOperation;
    return MemoryPreferences._(adapter);
  }

  final InMemoryPreferencesBackend backend;
  Map<String, List<String>> get values => backend.values;
  Map<String, String> get strings => backend.strings;
  Map<String, bool> get bools => backend.bools;
}
