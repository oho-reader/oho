import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../database/repositories/preferences.dart';
import '../sources/sources.dart';
import '../comics/comics.dart';
import '../sources/filter_selection.dart';

class ExploreCatalogModel extends ChangeNotifier {
  ExploreCatalogModel._(
    this._sources,
    this._store,
    this._order,
    this._filters,
    this._disabled,
  );
  final SourceFilterSelections _filters;
  static const filtersStorageKey = 'explore.filters';

  Map<String, Object?> filtersFor(
    SourceExplore entry, {
    List<SearchFilter>? groups,
  }) =>
      _sources.sharedFiltersFor(entry.sourceId, groups ?? entry.filterGroups) ??
      _filters.forKey(entry.key, groups ?? entry.filterGroups);

  void setFilters(
    SourceExplore entry,
    Map<String, Object?> values, {
    List<SearchFilter>? groups,
  }) {
    if (!_sources.setSharedFilters(
      entry.sourceId,
      groups ?? entry.filterGroups,
      values,
    )) {
      _filters.apply(entry.key, groups ?? entry.filterGroups, values);
    }
    notifyListeners();
    unawaited(_save());
  }

  static const storageKey = 'explore.order';
  static const disabledStorageKey = 'explore.disabled';
  final Set<String> _disabled;
  final SourcesModel _sources;
  final PreferencesRepository _store;
  final List<String> _order;
  List<SourceExplore> _entries = const [];
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  int _filterVersion = 0;
  String? _error;

  List<SourceExplore> get allEntries => List.unmodifiable(_entries);
  List<SourceExplore> get entries =>
      List.unmodifiable(_entries.where((entry) => isEnabled(entry.key)));

  bool isEnabled(String key) => !_disabled.contains(key);

  Future<void> setEnabled(String key, bool enabled) {
    if (!_entries.any((entry) => entry.key == key) ||
        isEnabled(key) == enabled) {
      return Future.value();
    }
    if (enabled) {
      _disabled.remove(key);
    } else {
      _disabled.add(key);
    }
    notifyListeners();
    return _save();
  }

  String? get error => _error;
  Future<void> get saved => _pendingWrite;

  static Future<ExploreCatalogModel> load(
    SourcesModel sources, [
    PreferencesRepository? store,
  ]) async {
    store ??= PreferencesRepository();
    await sources.restoreFilters();
    final raw = await store.getStringList(storageKey) ?? [];
    final catalog = ExploreCatalogModel._(
      sources,
      store,
      raw.toSet().toList(),
      SourceFilterSelections(await store.getString(filtersStorageKey)),
      (await store.getStringList(disabledStorageKey) ?? []).toSet(),
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  void _sync() {
    final available = _sources.explore;
    var added = false;
    for (final entry in available) {
      if (!_order.contains(entry.key)) {
        _order.add(entry.key);
        added = true;
      }
    }
    available.sort(
      (a, b) => _order.indexOf(a.key).compareTo(_order.indexOf(b.key)),
    );
    final changed =
        _filterVersion != _sources.filterVersion ||
        available.length != _entries.length ||
        List.generate(available.length, (i) => i).any(
          (i) =>
              available[i].key != _entries[i].key ||
              available[i].revision != _entries[i].revision,
        );
    _filterVersion = _sources.filterVersion;
    _entries = available;
    if (added) unawaited(_save());
    if (changed) notifyListeners();
  }

  Future<void> reorder(int oldIndex, int newIndex) {
    final visible = [..._entries];
    visible.insert(newIndex, visible.removeAt(oldIndex));
    final keys = _entries.map((entry) => entry.key).toSet();
    var index = 0;
    for (var i = 0; i < _order.length; i++) {
      if (keys.contains(_order[i])) _order[i] = visible[index++].key;
    }
    _entries = visible;
    notifyListeners();
    return _save();
  }

  Future<void> _save() {
    final snapshot = List<String>.of(_order);
    final filters = _filters.json;
    final disabled = _disabled.toList();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _sources.filtersSaved;
        await _store.setStringList(storageKey, snapshot);
        await _store.setStringList(disabledStorageKey, disabled);
        await _store.setString(filtersStorageKey, filters);
        if (!_disposed) {
          _error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          _error = '未能保存探索设置，重启后可能丢失';
          notifyListeners();
        }
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _sources.removeListener(_sync);
    super.dispose();
  }
}

class ExploreSection {
  ExploreSection(String sourceId, Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      comics = [
        for (final value in data['comics'] as List)
          ComicSummary.fromJson(sourceId, value as Map),
      ],
      more = data['more'] == null
          ? null
          : Map<String, Object?>.unmodifiable(data['more'] as Map);
  final String id;
  final String title;
  final List<ComicSummary> comics;
  final Map<String, Object?>? more;
}
