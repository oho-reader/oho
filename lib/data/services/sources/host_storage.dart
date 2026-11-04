import 'dart:convert';

import 'package:oho/data/services/database/sources.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/domain/source_constraints.dart';

/// Runtime-local declarations and source-owned storage. Never calls a repository.
class SourceHostStorage {
  SourceHostStorage(this.id, this.store, this.secrets);
  final String id;
  final SourcesStore store;
  final SourceSecrets secrets;
  Map<String, Map<String, Object?>> declarations = {};

  Object? _settingValue(String key, Object? value) {
    final declaration = declarations[key];
    if (declaration == null || value == '') return value;
    return normalizeSourceSetting(declaration, value);
  }

  Future<Object?> read(String namespace, String key) async {
    if (namespace == 'secret') {
      final value = await secrets.read(id, 'state/$key');
      return value == null ? null : jsonDecode(value);
    }
    if (namespace == 'state') return store.state(id, key);
    final setting = await store.setting(id, key);
    if (setting == null) {
      return _settingValue(key, declarations[key]?['default']);
    }
    final value = setting.secret
        ? await secrets.read(id, 'settings/$key')
        : setting.valueJson;
    return _settingValue(
      key,
      value == null ? (declarations[key]?['default']) : jsonDecode(value),
    );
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
  }
}
