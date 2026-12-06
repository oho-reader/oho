import 'dart:convert';

import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/domain/source_constraints.dart';

/// Runtime-local declarations and source-owned storage. Never calls a repository.
class SourceHostStorage {
  SourceHostStorage(this.id, this.store, this.secrets);
  final String id;
  final SourcesStore store;
  final SourceSecrets secrets;
  Map<String, Map<String, Object?>> declarations = {};
  final _cache = <String, Object?>{};

  void invalidateSettings() {
    _cache.removeWhere((key, _) => key.startsWith('settings:'));
  }

  Object? _settingValue(String key, Object? value) {
    final declaration = declarations[key];
    if (declaration == null || value == '') return value;
    return normalizeSourceSetting(declaration, value);
  }

  Future<Object?> read(String namespace, String key) async {
    final cacheKey = '$namespace:$key';
    if (_cache.containsKey(cacheKey)) return _cache[cacheKey];
    Object? resolved;
    if (namespace == 'secret') {
      final value = await secrets.read(id, 'state/$key');
      resolved = value == null ? null : jsonDecode(value);
    } else if (namespace == 'state') {
      resolved = await store.state(id, key);
    } else {
      final setting = await store.setting(id, key);
      if (setting == null) {
        resolved = _settingValue(key, declarations[key]?['default']);
      } else {
        final value = setting.secret
            ? await secrets.read(id, 'settings/$key')
            : setting.valueJson;
        resolved = _settingValue(
          key,
          value == null ? (declarations[key]?['default']) : jsonDecode(value),
        );
      }
    }
    _cache[cacheKey] = resolved;
    return resolved;
  }

  Future<void> write(String namespace, String key, Object? value) async {
    if (namespace == 'secret') {
      await secrets.write(
        id,
        'state/$key',
        value == null ? null : jsonEncode(value),
      );
    } else {
      await store.saveState(id, key, value);
    }
    _cache['$namespace:$key'] = value;
  }
}
