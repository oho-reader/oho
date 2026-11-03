import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../database/repositories/preferences.dart';
import '../sources/sources.dart';
import '../sources/filter_selection.dart';

class CategoryEntry {
  CategoryEntry(this.source, this.title, Map target)
    : target = Map<String, Object?>.unmodifiable(target);
  final CategorySource source;
  final String title;
  final Map<String, Object?> target;
}

class CategoryGroup {
  const CategoryGroup(this.title, this.items);
  final String title;
  final List<CategoryEntry> items;
}

class CategoryCatalogModel extends ChangeNotifier {
  CategoryCatalogModel._(
    this._sources,
    this._store,
    this._selectedId,
    this._order,
    this._filters,
    this._disabled,
  );
  final SourceFilterSelections _filters;
  static const filtersStorageKey = 'category.filters';

  Map<String, Object?> filtersFor(
    CategorySource source, {
    List<SearchFilter>? groups,
    Map<String, Object?>? target,
  }) =>
      _sources.sharedFiltersFor(source.id, groups ?? source.filters) ??
      _filters.forKey(
        target == null ? source.id : jsonEncode([source.id, target]),
        groups ?? source.filters,
      );

  void setFilters(
    CategorySource source,
    Map<String, Object?> values, {
    List<SearchFilter>? groups,
    Map<String, Object?>? target,
  }) {
    if (!_sources.setSharedFilters(
      source.id,
      groups ?? source.filters,
      values,
    )) {
      _filters.apply(
        target == null ? source.id : jsonEncode([source.id, target]),
        groups ?? source.filters,
        values,
      );
    }
    notifyListeners();
    unawaited(_saveOrder());
  }

  static const storageKey = 'category.source';
  static const orderStorageKey = 'category.order';
  static const disabledStorageKey = 'category.disabled';
  final Set<String> _disabled;
  final SourcesModel _sources;
  final PreferencesRepository _store;
  String? _selectedId;
  final List<String> _order;
  List<CategorySource> _entries = const [];
  Future<void> _saved = Future.value();
  bool _disposed = false;
  int _filterVersion = 0;
  String? error;

  List<CategorySource> get allEntries => List.unmodifiable(_entries);
  List<CategorySource> get entries =>
      List.unmodifiable(_entries.where((entry) => isEnabled(entry.id)));
  CategorySource? get selected =>
      entries.where((entry) => entry.id == _selectedId).firstOrNull;

  bool isEnabled(String id) => !_disabled.contains(id);

  Future<void> setEnabled(String id, bool enabled) {
    if (!_entries.any((entry) => entry.id == id) || isEnabled(id) == enabled) {
      return Future.value();
    }
    if (enabled) {
      _disabled.remove(id);
    } else {
      _disabled.add(id);
    }
    if (selected == null) _selectedId = entries.firstOrNull?.id;
    notifyListeners();
    return _saveOrder();
  }

  Future<void> get saved => _saved;

  static Future<CategoryCatalogModel> load(
    SourcesModel sources, [
    PreferencesRepository? store,
  ]) async {
    store ??= PreferencesRepository();
    await sources.restoreFilters();
    final catalog = CategoryCatalogModel._(
      sources,
      store,
      await store.getString(storageKey),
      (await store.getStringList(orderStorageKey) ?? []).toSet().toList(),
      SourceFilterSelections(await store.getString(filtersStorageKey)),
      (await store.getStringList(disabledStorageKey) ?? []).toSet(),
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  void _sync() {
    final entries = _sources.categorySources;
    var added = false;
    for (final entry in entries) {
      if (!_order.contains(entry.id)) {
        _order.add(entry.id);
        added = true;
      }
    }
    entries.sort(
      (a, b) => _order.indexOf(a.id).compareTo(_order.indexOf(b.id)),
    );
    final changed =
        _filterVersion != _sources.filterVersion ||
        entries.length != _entries.length ||
        List.generate(entries.length, (i) => i).any(
          (i) =>
              entries[i].id != _entries[i].id ||
              entries[i].revision != _entries[i].revision,
        );
    _filterVersion = _sources.filterVersion;
    _entries = entries;
    if (selected == null) _selectedId = this.entries.firstOrNull?.id;
    if (added) unawaited(_saveOrder());
    if (changed) notifyListeners();
  }

  void select(String id) {
    if (id == _selectedId || !entries.any((entry) => entry.id == id)) return;
    _selectedId = id;
    notifyListeners();
    _saved = _saved.then((_) async {
      try {
        await _store.setString(storageKey, id);
        if (!_disposed && error != null) {
          error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          error = '未能保存分类漫画源选择';
          notifyListeners();
        }
      }
    });
  }

  Future<void> reorder(int oldIndex, int newIndex) {
    final visible = [..._entries];
    visible.insert(newIndex, visible.removeAt(oldIndex));
    final ids = _entries.map((entry) => entry.id).toSet();
    var index = 0;
    for (var i = 0; i < _order.length; i++) {
      if (ids.contains(_order[i])) _order[i] = visible[index++].id;
    }
    _entries = visible;
    notifyListeners();
    return _saveOrder();
  }

  Future<void> _saveOrder() {
    final snapshot = List<String>.of(_order);
    final filters = _filters.json;
    final selectedId = _selectedId;
    final disabled = _disabled.toList();
    return _saved = _saved.then((_) async {
      try {
        await _sources.filtersSaved;
        await _store.setStringList(orderStorageKey, snapshot);
        await _store.setStringList(disabledStorageKey, disabled);
        await _store.setString(filtersStorageKey, filters);
        if (selectedId != null) await _store.setString(storageKey, selectedId);
        if (!_disposed) {
          error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          error = '未能保存分类设置，重启后可能丢失';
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
