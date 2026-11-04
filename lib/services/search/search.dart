import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/search/search.dart';
import '../source/catalog.dart';
import '../../models/comics/comics.dart';
import '../comics/pagination.dart';
import '../comics/cache.dart';
export '../../models/search/search.dart';

class SearchService implements Listenable {
  SearchService(this._sources, this.model, {this.cache}) {
    model.addListener(_syncCovers);
  }
  final SourceService _sources;
  final ComicCache? cache;

  /// Ownership of the injected model transfers to this service.
  final SearchCatalogModel model;
  bool _disposed = false;
  final _covers = <(String, String, String), Future<Uint8List>>{};
  static const storageKey = SearchCatalogModel.storageKey;
  List<SearchSource> get entries => model.entries;
  List<SearchSource> get _entries => model.entries;
  Future<void> get saved => model.saved;
  static const historyLimit = SearchCatalogModel.historyLimit;
  List<String> get history => model.history;
  SearchSource? get selected => model.selected;
  String? get error => model.error;
  Map<String, Object?> filtersFor(String sourceId) =>
      model.filtersFor(sourceId);
  void setFilter(String key, Object? value) => model.setFilter(key, value);
  bool applySelection(String sourceId, Map<String, Object?> filters) =>
      model.applySelection(sourceId, filters);
  void select(String id) => model.select(id);
  Future<void> reorder(int oldIndex, int newIndex) =>
      model.reorder(oldIndex, newIndex);
  void record(String query) => model.record(query);
  void removeHistory(String query) => model.removeHistory(query);
  void clearHistory() => model.clearHistory();

  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);
  void _syncCovers() {
    final revisions = {for (final entry in entries) entry.id: entry.revision};
    _covers.removeWhere((key, _) => revisions[key.$1] != key.$2);
  }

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
    if (source == null || _sources.model.tagSystem(sourceId) != 'ehtag') {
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

  Future<ComicPage> getPage(
    String sourceId,
    String query,
    int page, {
    Map<String, Object?>? filters,
    String? cursor,
    ComicSeekRequest? seek,
  }) async {
    final source = _entries.where((entry) => entry.id == sourceId).firstOrNull;
    if (source == null) {
      throw const SourceException('notFound', '搜索漫画源已更改或不可用，请重新搜索');
    }
    _check(source);
    final plugin = await _sources.load(sourceId);
    final data = await plugin.call('search', {
      'query': query,
      ...plugin.pageArguments(
        'search',
        page,
        cursor: cursor,
        seek: seek?.toJson(),
      ),
      'filters': sourceFilterValues(
        source.filters,
        filters ?? filtersFor(sourceId),
      ),
    }) as Map;
    _check(source);
    for (final comic in data['items'] as List) {
      cache?.remember(sourceId, comic as Map);
    }
    return ComicPage.fromJson(
      sourceId,
      data,
      pagination: plugin.pagination('search'),
      allowSinglePage: false,
    );
  }

  Future<Uint8List> readCover(ComicSummary comic) {
    final entry = _entries.where((entry) => entry.id == comic.sourceId).first;
    final shared = cache;
    if (shared != null) {
      comic = shared.resolve(comic);
      return shared.cover(
        comic,
        entry.revision,
        () async => (await _sources.load(entry.id)).readCover(comic.coverUrl!),
      );
    }
    final key = (entry.id, entry.revision, comic.coverUrl!);
    return _covers.putIfAbsent(key, () {
      final future = () async {
        final plugin = await _sources.load(entry.id);
        return plugin.readCover(comic.coverUrl!);
      }();
      future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_covers[key], future)) _covers.remove(key);
        },
      );
      return future;
    });
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    model.removeListener(_syncCovers);
    _covers.clear();
    model.dispose();
  }
}
