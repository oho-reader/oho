import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:oho/data/preferences/source_filter_selections.dart';
import 'package:oho/data/preferences/source_order.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/source.dart';

class ExplorePreferences extends ChangeNotifier {
  ExplorePreferences._(
    this._sources,
    this._store,
    this._order,
    this._filters,
    this._disabled,
  ) {
    _unsubscribe = _store.subscribe(const {
      PrefKeys.exploreOrder,
      PrefKeys.exploreDisabled,
      PrefKeys.exploreFilters,
    }, reload);
  }
  late final PreferenceUnsubscribe _unsubscribe;
  SourceFilterSelections _filters;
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
  final SourceRegistry _sources;
  final PreferencesStore _store;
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

  static Future<ExplorePreferences> load(
    SourceRegistry sources, [
    PreferencesStore? store,
  ]) async {
    store ??= PreferencesStore();
    await sources.restoreFilters();
    final raw = await store.get(PrefKeys.exploreOrder) ?? [];
    final catalog = ExplorePreferences._(
      sources,
      store,
      raw.toSet().toList(),
      SourceFilterSelections(await store.get(PrefKeys.exploreFilters)),
      (await store.get(PrefKeys.exploreDisabled) ?? []).toSet(),
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  Future<void> reload() async {
    await saved;
    if (_disposed) return;
    final raw = await _store.get(PrefKeys.exploreOrder) ?? [];
    final filters = SourceFilterSelections(
      await _store.get(PrefKeys.exploreFilters),
    );
    final disabled = (await _store.get(PrefKeys.exploreDisabled) ?? []).toSet();
    if (_disposed) return;
    _order
      ..clear()
      ..addAll(raw.toSet());
    _filters = filters;
    _disabled
      ..clear()
      ..addAll(disabled);
    _error = null;
    _sync(forceNotify: true);
  }

  void _sync({bool forceNotify = false}) {
    final available = _sources.explore;
    final added = syncSourceOrder(
      available,
      _order,
      keyOf: (entry) => entry.key,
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
    if (changed || forceNotify) notifyListeners();
  }

  Future<void> reorder(int oldIndex, int newIndex) {
    _entries = reorderSources(
      _entries,
      _order,
      oldIndex,
      newIndex,
      keyOf: (entry) => entry.key,
    );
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
        await _store.runAtomic((tx) async {
          await tx.set(PrefKeys.exploreOrder, snapshot);
          await tx.set(PrefKeys.exploreDisabled, disabled);
          await tx.set(PrefKeys.exploreFilters, filters);
        });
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
    if (!_disposed) {
      _disposed = true;
      _unsubscribe();
      _sources.removeListener(_sync);
    }
    super.dispose();
  }
}
