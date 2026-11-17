import 'package:shared_preferences/shared_preferences.dart';
import 'package:oho/data/services/logging/log.dart';

/// Non-relational settings. Records values actually read or written, not a dump
/// of unrelated storage. The caller owns the logger.
class PreferencesStore {
  PreferencesStore([SharedPreferencesAsync? storage]) : this._(storage, null);
  PreferencesStore.logged(AppLog log, [SharedPreferencesAsync? storage])
    : this._(storage, log);
  PreferencesStore._(SharedPreferencesAsync? storage, this._log)
    : _storage = storage ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _storage;
  final AppLog? _log;
  final _known = <String, Object?>{};

  Future<T> _read<T>(String key, Future<T> Function() read) async {
    try {
      final value = await read();
      _known[key] = value;
      _log?.record(
        LogLevel.info,
        'preferences',
        'configuration',
        policy: LogPolicy.diagnostic,
        fields: {'key': key, 'value': value},
      );
      return value;
    } catch (error, stack) {
      _log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'key': key},
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async {
    try {
      final values = await _storage.getAll(allowList: allowList);
      _known.addAll(values);
      _log?.record(
        LogLevel.info,
        'preferences',
        'configuration',
        policy: LogPolicy.diagnostic,
        fields: {'values': values},
      );
      return values;
    } catch (error, stack) {
      _log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'keys': allowList?.toList()},
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<void> _write(
    String key,
    Object? value,
    Future<void> Function() work,
  ) async {
    Future<void> save() async {
      await work();
      _known[key] = value;
    }

    final logger = _log;
    if (logger == null) return save();
    await logger.run(
      'preferences',
      'save',
      save,
      policy: LogPolicy.diagnostic,
      fields: {
        'key': key,
        'before': _known.containsKey(key) ? _known[key] : {'unknown': true},
        'after': value,
      },
    );
  }

  Future<void> remove(String key) =>
      _write(key, null, () => _storage.remove(key));

  Future<void> replaceAllowed(
    Map<String, Object?> values,
    Set<String> keys,
  ) async {
    for (final key in keys) {
      final value = values[key];
      if (value == null) {
        await remove(key);
      } else if (value is String) {
        await setString(key, value);
      } else if (value is bool) {
        await setBool(key, value);
      } else if (value is List) {
        await setStringList(key, value.cast<String>());
      } else {
        throw FormatException('不支持的设置类型：$key');
      }
    }
  }

  Future<String?> getString(String key) =>
      _read(key, () => _storage.getString(key));
  Future<List<String>?> getStringList(String key) =>
      _read(key, () => _storage.getStringList(key));
  Future<bool?> getBool(String key) => _read(key, () => _storage.getBool(key));
  Future<void> setString(String key, String value) =>
      _write(key, value, () => _storage.setString(key, value));
  Future<void> setStringList(String key, List<String> value) =>
      _write(key, value, () => _storage.setStringList(key, value));
  Future<void> setBool(String key, bool value) =>
      _write(key, value, () => _storage.setBool(key, value));
}
