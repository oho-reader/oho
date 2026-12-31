import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/preferences/search_preferences.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

class SearchRepository implements Listenable {
  SearchRepository(this._sources, this.preferences, {this._cache});
  final SourceRepository _sources;
  final ComicCache? _cache;

  /// Ownership of the injected preferences transfers to this service.
  final SearchPreferences preferences;
  bool _disposed = false;
  static const storageKey = SearchPreferences.storageKey;
  List<SearchSource> get entries => preferences.entries;
  List<SearchSource> get _entries => preferences.entries;
  Future<void> get saved => preferences.saved;
  static const historyLimit = SearchPreferences.historyLimit;
  List<String> get history => preferences.history;
  SearchSource? get selected => preferences.selected;
  String? get error => preferences.error;
  Map<String, Object?> filtersFor(String sourceId) =>
      preferences.filtersFor(sourceId);
  void setFilter(String key, Object? value) =>
      preferences.setFilter(key, value);
  bool applySelection(String sourceId, Map<String, Object?> filters) =>
      preferences.applySelection(sourceId, filters);
  void select(String id) => preferences.select(id);
  Future<void> reorder(int oldIndex, int newIndex) =>
      preferences.reorder(oldIndex, newIndex);
  void record(String query) => preferences.record(query);
  void removeHistory(String query) => preferences.removeHistory(query);
  void clearHistory() => preferences.clearHistory();

  @override
  void addListener(VoidCallback listener) => preferences.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      preferences.removeListener(listener);

  ComicCursorCache? listCache(
    SearchSource source,
    String query,
    Map<String, Object?> filters,
  ) => _cache?.cursorList(
    CursorListKey.search(
      sourceId: source.id,
      revision: source.revision,
      query: query,
      filters: filters,
    ),
  );

  void _check(SearchSource source) {
    if (!_entries.any(
      (current) =>
          current.id == source.id && current.revision == source.revision,
    )) {
      throw const SourceException('notFound', '搜索漫画源已更改或不可用，请重新搜索');
    }
  }

  /// EhTag suggestions are local; only the selected source owns query syntax.
  Future<String> tagQuery(
    String sourceId,
    String namespace,
    String name,
  ) async {
    final source = entries.where((entry) => entry.id == sourceId).firstOrNull;
    if (source == null || _sources.registry.tagSystem(sourceId) != 'ehtag') {
      throw const SourceException('notFound', '漫画源已更改或不可用');
    }
    _check(source);
    final plugin = await _sources.load(sourceId);
    final query = plugin.supports('formatTagQuery')
        ? await plugin.call('formatTagQuery', {
            'namespace': namespace,
            'name': name,
          }) as String
        : '$namespace:${RegExp(r'[\s"\\]').hasMatch(name) ? jsonEncode(name) : name}';
    _check(source);
    return query;
  }

  Future<List<SearchFilter>> loadFilters(String sourceId) async {
    final source = _entries.where((entry) => entry.id == sourceId).firstOrNull;
    if (source == null) {
      throw const SourceException('notFound', '搜索漫画源已更改或不可用，请重新搜索');
    }
    if (!source.dynamicFilters) return source.filters;
    _check(source);
    final plugin = await _sources.load(sourceId);
    final groups = await plugin.searchFilters(fallback: source.filters);
    _check(source);
    return groups;
  }

  Future<ComicPage> getPage(
    String sourceId,
    String query,
    int page, {
    Map<String, Object?>? filters,
    List<SearchFilter>? filterGroups,
    String? cursor,
    ComicSeekRequest? seek,
  }) async {
    final source = _entries.where((entry) => entry.id == sourceId).firstOrNull;
    if (source == null) {
      throw const SourceException('notFound', '搜索漫画源已更改或不可用，请重新搜索');
    }
    _check(source);
    final plugin = await _sources.load(sourceId);
    final dynamicFilters = plugin.supports('getSearchFilters');
    final groups = dynamicFilters
        ? (filterGroups ?? await plugin.searchFilters(fallback: source.filters))
        : source.filters;
    final data = await plugin.call('search', {
      'query': query,
      ...plugin.pageArguments(
        'search',
        page,
        cursor: cursor,
        seek: seek?.toJson(),
      ),
      'filters': sourceFilterValues(
        groups,
        filters ?? (dynamicFilters ? const {} : filtersFor(sourceId)),
      ),
    }) as Map;
    _check(source);
    return ComicPage.fromJson(
      sourceId,
      data,
      pagination: plugin.pagination('search'),
      allowSinglePage: false,
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    preferences.dispose();
  }
}
