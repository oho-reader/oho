import 'package:flutter/foundation.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/preferences/category_preferences.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

class CategoryRepository implements Listenable {
  CategoryRepository(this._sources, this.preferences, {this._cache}) {
    preferences.addListener(_syncCovers);
  }
  final SourceRepository _sources;
  final ComicCache? _cache;

  /// Ownership of the injected preferences transfers to this service.
  final CategoryPreferences preferences;
  bool _disposed = false;
  final _covers = <(String, String, String), Future<Uint8List>>{};
  static const storageKey = CategoryPreferences.storageKey;
  List<CategorySource> get entries => preferences.entries;
  List<CategorySource> get _entries => preferences.entries;
  Future<void> get saved => preferences.saved;
  static const orderStorageKey = CategoryPreferences.orderStorageKey;
  CategorySource? get selected => preferences.selected;
  String? get error => preferences.error;
  void select(String id) => preferences.select(id);
  Future<void> reorder(int oldIndex, int newIndex) =>
      preferences.reorder(oldIndex, newIndex);

  @override
  void addListener(VoidCallback listener) => preferences.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      preferences.removeListener(listener);
  void _syncCovers() {
    final revisions = {for (final entry in entries) entry.id: entry.revision};
    _covers.removeWhere((key, _) => revisions[key.$1] != key.$2);
  }

  ComicCursorCache? listCache(
    CategoryEntry entry,
    Map<String, Object?> filters,
  ) => _cache?.cursorList(
    CursorListKey.list(
      sourceId: entry.source.id,
      revision: entry.source.revision,
      target: entry.target,
      filters: filters,
    ),
  );

  void _check(CategorySource source) {
    if (!_entries.any(
      (entry) => entry.id == source.id && entry.revision == source.revision,
    )) {
      throw const SourceException('notFound', '漫画源已更改或不可用，请返回分类页');
    }
  }

  Future<List<CategoryGroup>> getCategories(CategorySource source) async {
    _check(source);
    final plugin = await _sources.load(source.id);
    if (!plugin.supports('getCategories')) return const [];
    final data = await plugin.call('getCategories') as List;
    _check(source);
    return [
      for (final group in data.cast<Map>())
        CategoryGroup(group['title'] as String, [
          for (final item in (group['items'] as List).cast<Map>())
            CategoryEntry(
              source,
              item['title'] as String,
              item['target'] as Map,
            ),
        ]),
    ];
  }

  Future<List<SearchFilter>> getFilters(CategoryEntry entry) async {
    _check(entry.source);
    final groups = await (await _sources.load(entry.source.id))
        .listFilters(entry.target, fallback: entry.source.filters);
    _check(entry.source);
    return groups;
  }

  Future<ComicPage> getPage(
    CategoryEntry entry,
    int page, {
    Map<String, Object?>? filters,
    List<SearchFilter>? filterGroups,
    String? cursor,
    ComicSeekRequest? seek,
  }) async {
    _check(entry.source);
    final plugin = await _sources.load(entry.source.id);
    final groups =
        filterGroups ??
        await plugin.listFilters(entry.target, fallback: entry.source.filters);
    final data = await plugin.call('getList', {
      'target': entry.target,
      ...plugin.pageArguments(
        'getList',
        page,
        cursor: cursor,
        seek: seek?.toJson(),
      ),
      'filters': sourceFilterValues(
        groups,
        filters ?? preferences.filtersFor(entry.source),
      ),
    }) as Map;
    _check(entry.source);
    return ComicPage.fromJson(
      entry.source.id,
      data,
      pagination: plugin.pagination('getList'),
    );
  }

  Future<Uint8List> readCover(CategoryEntry entry, ComicSummary comic) {
    _check(entry.source);
    final shared = _cache;
    if (shared != null) {
      return shared.cover(
        comic,
        entry.source.revision,
        () async =>
            (await _sources.load(entry.source.id)).readCover(comic.coverUrl!),
      );
    }
    final key = (entry.source.id, entry.source.revision, comic.coverUrl!);
    return _covers.putIfAbsent(key, () {
      final future = () async {
        final plugin = await _sources.load(entry.source.id);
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
    preferences.removeListener(_syncCovers);
    _covers.clear();
    preferences.dispose();
  }
}
