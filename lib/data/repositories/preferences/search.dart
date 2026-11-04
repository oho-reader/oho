import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/source.dart';

class SearchPreferences extends ChangeNotifier {
  SearchPreferences._(
    this._sources,
    this._store,
    this._history,
    this._selectedId,
    this._filters,
    this._order,
    this._disabled,
  );

  static const storageKey = 'search.preferences';
  static const historyLimit = 50;
  final SourceRegistry _sources;
  final PreferencesStore _store;
  final List<String> _history;
  String? _selectedId;
  final Map<String, Map<String, Object?>> _filters;
  final List<String> _order;
  final Set<String> _disabled;

  Map<String, Object?> filtersFor(String sourceId) {
    final source = _entries.where((entry) => entry.id == sourceId).firstOrNull;
    return _sources.sharedFiltersFor(sourceId, source?.filters ?? []) ??
        Map.unmodifiable(
          sourceFilterValues(source?.filters ?? [], _filters[sourceId] ?? {}),
        );
  }

  void setFilter(String key, Object? value) {
    final source = selected;
    final filter = source?.filters
        .where((filter) => filter.key == key)
        .firstOrNull;
    if (source == null ||
        filter == null ||
        !filter.enabled ||
        !filter.accepts(value)) {
      return;
    }
    if (filtersFor(source.id)[key] == value) return;
    if (!_sources.setSharedFilters(source.id, source.filters, {
      ...filtersFor(source.id),
      key: value,
    })) {
      (_filters[source.id] ??= {})[key] = value;
    }
    notifyListeners();
    unawaited(_save());
  }

  /// Commit a dialog's selection in one notification so consumers never search
  /// with a partially applied source/filter combination.
  bool applySelection(String sourceId, Map<String, Object?> values) {
    final source = entries.where((entry) => entry.id == sourceId).firstOrNull;
    if (source == null) return false;
    final current = filtersFor(sourceId);
    final choices = <String, Object?>{
      for (final filter in source.filters)
        if (filter.enabled && filter.choice(values[filter.key]) != null)
          filter.key: filter.choice(values[filter.key])
        else if (!filter.enabled && current.containsKey(filter.key))
          filter.key: current[filter.key],
    };
    _selectedId = sourceId;
    if (!_sources.setSharedFilters(sourceId, source.filters, choices)) {
      _filters[sourceId] = choices;
    }
    notifyListeners();
    unawaited(_save());
    return true;
  }

  List<SearchSource> _entries = const [];
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  int _filterVersion = 0;
  String? _error;

  List<String> get history => List.unmodifiable(_history);
  List<SearchSource> get allEntries => List.unmodifiable(_entries);
  List<SearchSource> get entries =>
      List.unmodifiable(_entries.where((entry) => isEnabled(entry.id)));
  SearchSource? get selected =>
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
    return _save();
  }

  String? get error => _error;
  Future<void> get saved => _pendingWrite;

  static Future<SearchPreferences> load(
    SourceRegistry sources, [
    PreferencesStore? store,
  ]) async {
    store ??= PreferencesStore();
    await sources.restoreFilters();
    final raw = await store.getString(storageKey);
    Map data = const {};
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) data = decoded;
      } on FormatException {
        // Malformed local preferences must not prevent searching.
      }
    }
    final history = data['history'];
    final catalog = SearchPreferences._(
      sources,
      store,
      history is List
          ? history
                .whereType<String>()
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toSet()
                .take(historyLimit)
                .toList()
          : [],
      data['source'] is String ? data['source'] as String : null,
      {
        if (data['filters'] is Map)
          for (final entry in (data['filters'] as Map).entries)
            if (entry.key is String && entry.value is Map)
              entry.key as String: {
                for (final value in (entry.value as Map).entries)
                  if (value.key is String &&
                      (value.value is String || value.value is List))
                    value.key as String: value.value,
              },
      },
      data['order'] is List
          ? (data['order'] as List).whereType<String>().toSet().toList()
          : [],
      data['disabled'] is List
          ? (data['disabled'] as List).whereType<String>().toSet()
          : <String>{},
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  void _sync() {
    final entries = _sources.searchable;
    // Unseen sources use a stable default, never the source manager's order.
    entries.sort((a, b) => a.id.compareTo(b.id));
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
    if (added) unawaited(_save());
    if (changed) notifyListeners();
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
    return _save();
  }

  void select(String id) {
    if (id == _selectedId || !entries.any((entry) => entry.id == id)) return;
    _selectedId = id;
    notifyListeners();
    unawaited(_save());
  }

  void record(String query) {
    query = query.trim();
    if (query.isEmpty || selected == null) return;
    _history.remove(query);
    _history.insert(0, query);
    if (_history.length > historyLimit) _history.removeLast();
    notifyListeners();
    unawaited(_save());
  }

  void removeHistory(String query) {
    _history.remove(query);
    notifyListeners();
    unawaited(_save());
  }

  void clearHistory() {
    _history.clear();
    notifyListeners();
    unawaited(_save());
  }

  Future<void> _save() {
    final snapshot = jsonEncode({
      'source': _selectedId,
      'history': _history,
      'filters': _filters,
      'order': _order,
      'disabled': _disabled.toList(),
    });
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _sources.filtersSaved;
        await _store.setString(storageKey, snapshot);
        if (!_disposed && _error != null) {
          _error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          _error = '未能保存搜索偏好，重启后可能丢失';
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
