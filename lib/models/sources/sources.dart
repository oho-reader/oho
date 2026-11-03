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
    this.pagination = 'page',
  });
  final String id;
  final String name;
  final String revision;
  final List<SearchFilter> filters;
  final String pagination;
}

/// One source-defined dropdown or multi-select filter group.
class SearchFilter {
  SearchFilter(Map<String, Object?> declaration)
    : key = declaration['key'] as String,
      label = declaration['label'] as String,
      defaultValue = declaration['default'],
      multiple = declaration['type'] == 'multiselect',
      enabled = declaration['enabled'] != false,
      options = Map.unmodifiable({
        for (final option in declaration['options'] as List)
          (option as Map)['value'] as String: option['label'] as String,
      }) {
    validateSourceFilters([declaration]);
  }
  final String key;
  final String label;
  final Object? defaultValue;
  final bool multiple;
  bool accepts(Object? value) => multiple
      ? value is List &&
            value.every((v) => v is String && options.containsKey(v)) &&
            value.toSet().length == value.length
      : value is String && options.containsKey(value);
  Object? choice(Object? value) => accepts(value)
      ? (value is List
            ? List<String>.unmodifiable(value.cast<String>())
            : value)
      : defaultValue is List
      ? List<String>.unmodifiable((defaultValue as List).cast<String>())
      : defaultValue ?? (multiple ? const <String>[] : null);
  final bool enabled;
  final Map<String, String> options;
}

/// An enabled source shown in Category, including sources without categories.
class CategorySource {
  const CategorySource(
    this.id,
    this.name,
    this.revision, {
    this.filters = const [],
    this.pagination = 'page',
  });
  final String id;
  final String name;
  final String revision;
  final List<SearchFilter> filters;
  final String pagination;
}

class SourceExplore {
  SourceExplore(
    this.manifest,
    Map<String, Object?> declaration,
    this.revision, {
    List<SearchFilter> filters = const [],
    this.hasHome = false,
    this.pagination = 'page',
  }) : _declaration = Map.unmodifiable(declaration),
       _commonFilters = filters;
  final List<SearchFilter> _commonFilters;
  final bool hasHome;
  final String pagination;
  List<SearchFilter> get filterGroups => _declaration.containsKey('filters')
      ? [
          for (final filter in _declaration['filters'] as List)
            if ({'dropdown', 'multiselect'}.contains((filter as Map)['type']))
              SearchFilter(Map<String, Object?>.from(filter)),
        ]
      : _commonFilters;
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
  final Map<String, int> _settingsVersions = {};
  final _sharedFilters = <String, Map<String, Object?>>{};
  final _filterLoads = <String, Future<void>>{};
  Future<void> _filtersSaved = Future.value();
  int _filterVersion = 0;
  int get filterVersion => _filterVersion;
  Future<void> get filtersSaved => _filtersSaved;

  /// Host-owned preferences; source opt-in keeps other sources page-scoped.
  bool sharesFilters(String id) =>
      _descriptions[id]?['filterScope'] == 'source';

  Future<void> restoreFilters() async {
    await Future.wait([
      for (final id in _records.keys)
        _filterLoads.putIfAbsent(id, () async {
          final value = await _repository.state(id, '__oho.sharedFilters');
          if (value is Map && !_sharedFilters.containsKey(id)) {
            _sharedFilters[id] = Map<String, Object?>.from(value);
          }
        }),
    ]);
  }

  Map<String, Object?>? sharedFiltersFor(
    String id,
    List<SearchFilter> groups,
  ) => sharesFilters(id)
      ? Map.unmodifiable(sourceFilterValues(groups, _sharedFilters[id] ?? {}))
      : null;

  bool setSharedFilters(
    String id,
    List<SearchFilter> groups,
    Map<String, Object?> values,
  ) {
    if (!sharesFilters(id)) return false;
    final current = sharedFiltersFor(id, groups)!;
    final next = <String, Object?>{
      ...?_sharedFilters[id],
      for (final group in groups)
        group.key: group.enabled
            ? group.choice(values[group.key])
            : current[group.key],
    };
    if (jsonEncode(next) == jsonEncode(_sharedFilters[id])) return true;
    _sharedFilters[id] = next;
    // Serialize writes across all page models, not separately per caller.
    final write = _filtersSaved.then(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _filtersSaved = write.then(
      (_) => _repository.saveState(id, '__oho.sharedFilters', next),
    );
    _filterVersion++;
    notifyListeners();
    return true;
  }

  String _revision(SourceData row) => _settingsVersions.containsKey(row.id)
      ? '${row.scriptName}:${_settingsVersions[row.id]}'
      : row.scriptName;

  void settingsChanged(String id) {
    _settingsVersions[id] = (_settingsVersions[id] ?? 0) + 1;
    notifyListeners();
  }

  Map<String, SourceData> get records => Map.unmodifiable(_records);
  void remember(SourceData row) => _records[row.id] = row;
  void forget(String id) {
    _records.remove(id);
    _errors.remove(id);
    _descriptions.remove(id);
    _settingsVersions.remove(id);
    _sharedFilters.remove(id);
    _filterLoads.remove(id);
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

  /// Only explicit, currently available source declarations enable translation.
  String? tagSystem(String id) => _descriptions[id]?['tagSystem'] as String?;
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
            _revision(row),
            filters: _listFilters(row.id),
            pagination: sourcePagination(_descriptions[row.id]!, 'getList'),
            hasHome: (_descriptions[row.id]!['methods'] as List).contains(
              'getHome',
            ),
          ),
  ];

  /// Enabled sources that can interpret direct input, including non-search sources.
  List<({String id, String name, String revision})> get inputResolvers => [
    for (final row in _ordered)
      if (row.enabled &&
          (_descriptions[row.id]?['methods'] as List? ?? []).contains(
            'resolveInput',
          ))
        (id: row.id, name: row.manifest.name, revision: _revision(row)),
  ];

  List<SearchSource> get searchable => [
    for (final row in _ordered)
      if (row.enabled &&
          (_descriptions[row.id]?['methods'] as List? ?? []).contains('search'))
        SearchSource(
          row.id,
          row.manifest.name,
          _revision(row),
          pagination: sourcePagination(_descriptions[row.id]!, 'search'),
          filters: [
            for (final filter
                in _descriptions[row.id]?['searchFilters'] as List? ?? const [])
              SearchFilter(Map<String, Object?>.from(filter as Map)),
          ],
        ),
  ];
  List<SearchFilter> _listFilters(String id) => [
    for (final filter in _descriptions[id]?['listFilters'] as List? ?? const [])
      SearchFilter(Map<String, Object?>.from(filter as Map)),
  ];

  List<CategorySource> get favoriteSources => [
    for (final row in _ordered)
      if (row.enabled && _descriptions[row.id]?['favorites'] != null)
        CategorySource(
          row.id,
          row.manifest.name,
          _revision(row),
          pagination: sourcePagination(
            _descriptions[row.id]!,
            'getFavoriteComics',
          ),
        ),
  ];

  List<CategorySource> get categorySources => [
    for (final row in records.values)
      if (row.enabled)
        CategorySource(
          row.id,
          row.manifest.name,
          _revision(row),
          filters: _listFilters(row.id),
          pagination: sourcePagination(
            _descriptions[row.id] ?? const {},
            'getList',
          ),
        ),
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
  Future<void> remove(String id) async {
    await _filtersSaved.catchError((Object _) {});
    await _repository.remove(id);
  }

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

  Map<String, Object?> validateDeclaredSetting(
    String key,
    Object? value,
    List<Map<String, Object?>> settings,
  ) {
    final matches = settings.where((setting) => setting['key'] == key);
    if (matches.isEmpty) {
      throw const SourceException('notFound', 'Unknown setting');
    }
    final setting = matches.single;
    if (setting['enabled'] == false) {
      throw const SourceException('invalidData', 'Setting is disabled');
    }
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
    return setting;
  }

  Future<Map<String, Object?>> saveDeclaredSettings(
    String id,
    Map<String, Object?> values,
    List<Map<String, Object?>> settings,
  ) async {
    final declarations = {
      for (final entry in values.entries)
        entry.key: validateDeclaredSetting(entry.key, entry.value, settings),
    };
    final normalized = {
      for (final entry in values.entries)
        entry.key: normalizeSourceSetting(
          declarations[entry.key]!,
          entry.value,
        ),
    };
    final previousSecrets = <String, String?>{};
    try {
      for (final entry in normalized.entries) {
        final key = entry.key;
        previousSecrets[key] = await readSecret(id, 'settings/$key');
        await writeSecret(
          id,
          'settings/$key',
          declarations[key]!['secret'] == true ? jsonEncode(entry.value) : null,
        );
      }
      await _repository.saveSettings(id, {
        for (final entry in normalized.entries)
          entry.key: (
            value: entry.value,
            secret: declarations[entry.key]!['secret'] == true,
          ),
      });
    } catch (_) {
      for (final entry in previousSecrets.entries) {
        await writeSecret(id, 'settings/${entry.key}', entry.value);
      }
      rethrow;
    }
    return normalized;
  }

  Future<String?> readSecret(String id, String key) => _secrets.read(id, key);
  Future<void> writeSecret(String id, String key, String? value) =>
      _secrets.write(id, key, value);
  Future<void> removeSecrets(String id) => _secrets.removeSource(id);
}

/// Drop removed options and apply defaults after a target's declarations load.
Map<String, Object?> sourceFilterValues(
  List<SearchFilter> groups,
  Map<String, Object?> choices,
) => {for (final group in groups) group.key: ?group.choice(choices[group.key])};
