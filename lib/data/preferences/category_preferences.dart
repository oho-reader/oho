import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/preferences/source_filter_selections.dart';
import 'package:oho/data/preferences/source_order.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/source.dart';

class CategoryPreferences extends ChangeNotifier {
  CategoryPreferences._(
    this._sources,
    this._store,
    this._selectedId,
    this._order,
    this._filters,
    this._disabled,
  ) {
    _unsubscribe = _store.subscribe(const {
      PrefKeys.categorySource,
      PrefKeys.categoryOrder,
      PrefKeys.categoryDisabled,
      PrefKeys.categoryFilters,
    }, reload);
  }
  late final PreferenceUnsubscribe _unsubscribe;
  SourceFilterSelections _filters;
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
  final SourceRegistry _sources;
  final PreferencesStore _store;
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

  static Future<CategoryPreferences> load(
    SourceRegistry sources, [
    PreferencesStore? store,
  ]) async {
    store ??= PreferencesStore();
    await sources.restoreFilters();
    final catalog = CategoryPreferences._(
      sources,
      store,
      await store.get(PrefKeys.categorySource),
      (await store.get(PrefKeys.categoryOrder) ?? []).toSet().toList(),
      SourceFilterSelections(await store.get(PrefKeys.categoryFilters)),
      (await store.get(PrefKeys.categoryDisabled) ?? []).toSet(),
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  Future<void> reload() async {
    await saved;
    if (_disposed) return;
    final selectedId = await _store.get(PrefKeys.categorySource);
    final order = (await _store.get(PrefKeys.categoryOrder) ?? []).toSet();
    final filters = SourceFilterSelections(
      await _store.get(PrefKeys.categoryFilters),
    );
    final disabled = (await _store.get(PrefKeys.categoryDisabled) ?? [])
        .toSet();
    if (_disposed) return;
    _selectedId = selectedId;
    _order
      ..clear()
      ..addAll(order);
    _filters = filters;
    _disabled
      ..clear()
      ..addAll(disabled);
    error = null;
    _sync(forceNotify: true);
  }

  void _sync({bool forceNotify = false}) {
    final entries = _sources.categorySources;
    final added = syncSourceOrder(entries, _order, keyOf: (entry) => entry.id);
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
    if (changed || forceNotify) notifyListeners();
  }

  void select(String id) {
    if (id == _selectedId || !entries.any((entry) => entry.id == id)) return;
    _selectedId = id;
    notifyListeners();
    _saved = _saved.then((_) async {
      try {
        await _store.set(PrefKeys.categorySource, id);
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
    _entries = reorderSources(
      _entries,
      _order,
      oldIndex,
      newIndex,
      keyOf: (entry) => entry.id,
    );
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
        await _store.runAtomic((tx) async {
          await tx.set(PrefKeys.categoryOrder, snapshot);
          await tx.set(PrefKeys.categoryDisabled, disabled);
          await tx.set(PrefKeys.categoryFilters, filters);
          if (selectedId != null) {
            await tx.set(PrefKeys.categorySource, selectedId);
          }
        });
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
    if (!_disposed) {
      _disposed = true;
      _unsubscribe();
      _sources.removeListener(_sync);
    }
    super.dispose();
  }
}
