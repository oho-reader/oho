import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../database/repositories/preferences.dart';
import '../sources/sources.dart';

class SearchCatalogModel extends ChangeNotifier {
  SearchCatalogModel._(
    this._sources,
    this._store,
    this._history,
    this._selectedId,
  );

  static const storageKey = 'search.preferences';
  static const historyLimit = 50;
  final SourcesModel _sources;
  final PreferencesRepository _store;
  final List<String> _history;
  String? _selectedId;
  List<SearchSource> _entries = const [];
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _error;

  List<String> get history => List.unmodifiable(_history);
  List<SearchSource> get entries => List.unmodifiable(_entries);
  SearchSource? get selected =>
      _entries.where((entry) => entry.id == _selectedId).firstOrNull;
  String? get error => _error;
  Future<void> get saved => _pendingWrite;

  static Future<SearchCatalogModel> load(
    SourcesModel sources, [
    PreferencesRepository? store,
  ]) async {
    store ??= PreferencesRepository();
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
    final catalog = SearchCatalogModel._(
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
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  void _sync() {
    final entries = _sources.searchable;
    final changed =
        entries.length != _entries.length ||
        List.generate(entries.length, (i) => i).any(
          (i) =>
              entries[i].id != _entries[i].id ||
              entries[i].revision != _entries[i].revision,
        );
    _entries = entries;
    if (selected == null) _selectedId = entries.firstOrNull?.id;
    if (changed) notifyListeners();
  }

  void select(String id) {
    if (id == _selectedId || !_entries.any((entry) => entry.id == id)) return;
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
    final snapshot = jsonEncode({'source': _selectedId, 'history': _history});
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, snapshot);
        if (!_disposed && _error != null) {
          _error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          _error = '未能保存搜索记录，重启后可能丢失';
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
