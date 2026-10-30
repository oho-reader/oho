import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../database/database.dart' as db;
import '../../database/repositories/sources.dart';
import '../../database/repositories/source_secrets.dart';
import 'api.dart';
export 'api.dart' show SourceException, SourceManifest, SourceHostCall;

class InstalledSource {
  const InstalledSource(this.manifest, {required this.enabled, this.error});
  final SourceManifest manifest;
  final bool enabled;
  final String? error;
}

/// A searchable source and its installation identity.
class SearchSource {
  const SearchSource(
    this.id,
    this.name,
    this.revision, {
    this.filters = const [],
  });
  final String id;
  final String name;
  final String revision;
  final List<SearchFilter> filters;
}

/// One source-defined, single-choice search group.
class SearchFilter {
  SearchFilter(Map<String, Object?> declaration)
    : key = declaration['key'] as String,
      label = declaration['label'] as String,
      defaultValue = declaration['default'] as String?,
      enabled = declaration['enabled'] != false,
      options = Map.unmodifiable({
        for (final option in declaration['options'] as List)
          (option as Map)['value'] as String: option['label'] as String,
      });
  final String key;
  final String label;
  final String? defaultValue;
  final bool enabled;
  final Map<String, String> options;
}

/// An enabled source shown in Category, including sources without categories.
class CategorySource {
  const CategorySource(this.id, this.name, this.revision);
  final String id;
  final String name;
  final String revision;
}

class SourceExplore {
  SourceExplore(this.manifest, Map<String, Object?> declaration, this.revision)
    : _declaration = Map.unmodifiable(declaration);
  final SourceManifest manifest;
  final Map<String, Object?> _declaration;
  final String revision;
  String get sourceId => manifest.id;
  String get id => _declaration['id'] as String;
  String get key => jsonEncode([sourceId, id]);
  String get title => _declaration['title'] as String;
  String get label => '${manifest.name} · $title';
  Map<String, Object?> get target =>
      Map<String, Object?>.from(_declaration['target'] as Map);
  Map<String, Object?> get filters => {
    for (final filter in (_declaration['filters'] as List? ?? const []))
      if ((filter as Map)['default'] != null)
        filter['key'] as String: filter['default'],
  };
}

class SourceData {
  const SourceData({
    required this.id,
    required this.manifestJson,
    required this.scriptName,
    required this.enabled,
    this.sortOrder = 0,
  });
  final String id;
  final String manifestJson;
  final String scriptName;
  final bool enabled;
  final int sortOrder;
  SourceData copyWith({bool? enabled, int? sortOrder}) => SourceData(
    id: id,
    manifestJson: manifestJson,
    scriptName: scriptName,
    enabled: enabled ?? this.enabled,
    sortOrder: sortOrder ?? this.sortOrder,
  );
  SourceManifest get manifest =>
      SourceManifest.parse('/* @oho-source\n$manifestJson\n*/');
}

/// Registry and source-owned persistent values, independent of runtime handles.
class SourcesModel extends ChangeNotifier {
  SourcesModel(this._repository, {SourceSecrets? secrets})
    : _secrets = secrets ?? SecureSourceSecrets();
  final SourcesRepository _repository;
  final SourceSecrets _secrets;
  final Map<String, SourceData> _records = {};
  final Map<String, String> _errors = {};
  final Map<String, Map<String, Object?>> _descriptions = {};
  Map<String, SourceData> get records => Map.unmodifiable(_records);
  void remember(SourceData row) => _records[row.id] = row;
  void forget(String id) {
    _records.remove(id);
    _errors.remove(id);
    _descriptions.remove(id);
  }

  void setError(String id, String? error) {
    if (error == null) {
      _errors.remove(id);
    } else {
      _errors[id] = error;
    }
  }

  void describe(String id, Map<String, Object?> description) =>
      _descriptions[id] = Map.unmodifiable(description);
  void clearDescription(String id) => _descriptions.remove(id);
  void changed() => notifyListeners();
  List<SourceData> get _ordered => _records.values.toList()
    ..sort((a, b) {
      final order = a.sortOrder.compareTo(b.sortOrder);
      return order != 0 ? order : a.id.compareTo(b.id);
    });

  Future<void> reorder(List<String> ids) async {
    if (ids.length != _records.length ||
        ids.toSet().length != ids.length ||
        !ids.every(_records.containsKey)) {
      throw const SourceException('invalidData', 'Invalid source order');
    }
    await _repository.reorder(ids);
    for (var i = 0; i < ids.length; i++) {
      _records[ids[i]] = _records[ids[i]]!.copyWith(sortOrder: i);
    }
    notifyListeners();
  }

  List<InstalledSource> get installed => [
    for (final row in _ordered)
      InstalledSource(
        row.manifest,
        enabled: row.enabled,
        error: _errors[row.id],
      ),
  ];
  List<SourceExplore> get explore => [
    for (final row in records.values)
      if (row.enabled && _descriptions.containsKey(row.id))
        for (final item in _descriptions[row.id]!['explore'] as List)
          SourceExplore(
            row.manifest,
            Map<String, Object?>.from(item as Map),
            row.scriptName,
          ),
  ];
  List<SearchSource> get searchable => [
    for (final row in _ordered)
      if (row.enabled &&
          (_descriptions[row.id]?['methods'] as List? ?? []).contains('search'))
        SearchSource(
          row.id,
          row.manifest.name,
          row.scriptName,
          filters: [
            for (final filter
                in _descriptions[row.id]?['searchFilters'] as List? ?? const [])
              SearchFilter(Map<String, Object?>.from(filter as Map)),
          ],
        ),
  ];
  List<CategorySource> get categorySources => [
    for (final row in records.values)
      if (row.enabled)
        CategorySource(row.id, row.manifest.name, row.scriptName),
  ];
  Future<List<SourceData>> list() async => [
    for (final row in await _repository.list())
      SourceData(
        id: row.id,
        manifestJson: row.manifestJson,
        scriptName: row.scriptName,
        enabled: row.enabled,
        sortOrder: row.sortOrder,
      ),
  ];
  Future<void> save(SourceData row) => _repository.save(
    db.SourceRecord(
      id: row.id,
      manifestJson: row.manifestJson,
      scriptName: row.scriptName,
      enabled: row.enabled,
      sortOrder: row.sortOrder,
    ),
  );
  Future<void> setEnabled(String id, bool enabled) =>
      _repository.setEnabled(id, enabled);
  Future<void> remove(String id) => _repository.remove(id);
  Future<Object?> state(String id, String key) => _repository.state(id, key);
  Future<void> saveState(String id, String key, Object? value) =>
      _repository.saveState(id, key, value);
  Future<({bool secret, String? valueJson})?> setting(
    String id,
    String key,
  ) async {
    final row = await _repository.setting(id, key);
    return row == null ? null : (secret: row.secret, valueJson: row.valueJson);
  }

  Future<void> saveSetting(
    String id,
    String key,
    Object? value, {
    required bool secret,
  }) => _repository.saveSetting(id, key, value, secret: secret);
  Future<void> saveDeclaredSetting(
    String id,
    String key,
    Object? value,
    List<Map<String, Object?>> settings,
  ) async {
    final matches = settings.where((setting) => setting['key'] == key);
    if (matches.isEmpty) {
      throw const SourceException('notFound', 'Unknown setting');
    }
    final setting = matches.single;
    switch (setting['type']) {
      case 'textfield':
        if (value is! String) {
          throw const SourceException('invalidData', 'Expected text');
        }
      case 'switch':
        if (value is! bool) {
          throw const SourceException('invalidData', 'Expected boolean');
        }
      case 'dropdown':
        if (!(setting['options'] as List).any(
          (option) => (option as Map)['value'] == value,
        )) {
          throw const SourceException('invalidData', 'Unknown dropdown option');
        }
      default:
        throw const SourceException(
          'invalidData',
          'This setting is not editable',
        );
    }
    if (utf8.encode(jsonEncode(value)).length > 256 * 1024) {
      throw const SourceException('limitExceeded', 'Setting value too large');
    }
    final secret = setting['secret'] == true;
    if (secret) await writeSecret(id, 'settings/$key', jsonEncode(value));
    await saveSetting(id, key, value, secret: secret);
    if (!secret) await writeSecret(id, 'settings/$key', null);
  }

  Future<String?> readSecret(String id, String key) => _secrets.read(id, key);
  Future<void> writeSecret(String id, String key, String? value) =>
      _secrets.write(id, key, value);
  Future<void> removeSecrets(String id) => _secrets.removeSource(id);
}
