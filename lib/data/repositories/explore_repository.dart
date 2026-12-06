import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/preferences/explore_preferences.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

class ExploreRepository implements Listenable {
  ExploreRepository(this._sources, this.preferences, {ComicCache? cache})
    : _cache = cache ?? ComicCache(),
      _ownsCache = cache == null;
  final ComicCache _cache;
  final bool _ownsCache;
  final SourceRepository _sources;

  /// Ownership of the injected preferences transfers to this service.
  final ExplorePreferences preferences;
  bool _disposed = false;
  String _key(SourceExplore entry, Object query) => jsonEncode([
    entry.sourceId,
    entry.key,
    entry.revision,
    canonicalCacheValue(query),
  ]);

  ComicCursorCache listCache(
    SourceExplore entry,
    Map<String, Object?> filters,
  ) => _cache.cursorList(
    CursorListKey.list(
      sourceId: entry.sourceId,
      revision: entry.revision,
      target: entry.target,
      baseFilters: entry.filters,
      filters: filters,
    ),
  );

  String _homeKey(SourceExplore entry) => _key(entry, ['home', entry.target]);
  bool homeStale(SourceExplore entry) => _cache.stale(_homeKey(entry));

  List<ExploreSection>? cachedHome(SourceExplore entry) {
    final snapshot = _cache.list(_homeKey(entry));
    if (snapshot == null) return null;
    return [
      for (final section in snapshot['sections'] as List)
        ExploreSection(entry.sourceId, section as Map),
    ];
  }

  String _pageKey(
    SourceExplore entry,
    int page,
    Map<String, Object?> filters,
    String? cursor,
  ) => _key(entry, ['page', entry.target, filters, page, cursor]);
  bool pageStale(SourceExplore entry, {Map<String, Object?>? filters}) =>
      _cache.stale(
        _pageKey(entry, 1, filters ?? preferences.filtersFor(entry), null),
      );
  static const storageKey = ExplorePreferences.storageKey;
  List<SourceExplore> get entries => preferences.entries;
  List<SourceExplore> get _entries => preferences.entries;
  Future<void> get saved => preferences.saved;
  String? get error => preferences.error;
  Future<void> reorder(int oldIndex, int newIndex) =>
      preferences.reorder(oldIndex, newIndex);

  @override
  void addListener(VoidCallback listener) => preferences.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      preferences.removeListener(listener);
  void _check(SourceExplore entry) {
    if (!_entries.any(
      (current) =>
          current.key == entry.key && current.revision == entry.revision,
    )) {
      throw const SourceException('notFound', '探索栏目已更改或不可用，请返回探索页');
    }
  }

  final _homeLoads = <String, Future<List<ExploreSection>>>{};
  final _pageLoads = <String, Future<ComicPage>>{};

  /// Explicit refresh; callers render cachedHome before refreshing stale data.
  /// Sources without getHome retain their first-page simple list.
  Future<List<ExploreSection>> getHome(SourceExplore entry) {
    _check(entry);
    final key = _homeKey(entry);
    return _homeLoads.putIfAbsent(key, () {
      late final Future<List<ExploreSection>> request;
      request = _fetchHome(entry).whenComplete(() {
        if (identical(_homeLoads[key], request)) {
          _homeLoads.remove(key);
        }
      });
      return request;
    });
  }

  Future<List<ExploreSection>> _fetchHome(SourceExplore entry) async {
    _check(entry);
    final plugin = await _sources.load(entry.sourceId);
    final Map data;
    if (plugin.supports('getHome')) {
      data = await plugin.call('getHome', {'target': entry.target}) as Map;
    } else {
      final page = await getPage(entry, 1, forceRefresh: true);
      _check(entry);
      data = {
        'sections': [
          {
            'id': entry.id,
            'title': entry.title,
            'comics': [for (final item in page.items) item.toJson()],
            'more': entry.target,
          },
        ],
      };
    }
    _check(entry);
    _cache.putList(_homeKey(entry), entry.sourceId, {
      'sections': data['sections'],
    });
    return cachedHome(entry)!;
  }

  Future<List<SearchFilter>> getFilters(
    SourceExplore entry, {
    Map<String, Object?>? target,
    bool forceRefresh = false,
  }) async {
    _check(entry);
    final key = _key(entry, ['filters', target ?? entry.target]);
    final cached = _cache.list(key);
    if (!forceRefresh && cached != null) {
      return [
        for (final group in cached['groups'] as List)
          SearchFilter(Map<String, Object?>.from(group as Map)),
      ];
    }
    final result = await (await _sources.load(entry.sourceId))
        .listFilters(target ?? entry.target, fallback: entry.filterGroups);
    _check(entry);
    _cache.putList(key, entry.sourceId, {
      'groups': [
        for (final group in result)
          {
            'key': group.key,
            'label': group.label,
            'type': group.multiple ? 'multiselect' : 'dropdown',
            'default': group.defaultValue,
            'enabled': group.enabled,
            'options': [
              for (final option in group.options.entries)
                {'value': option.key, 'label': option.value},
            ],
          },
      ],
    });
    return result;
  }

  /// More targets use this same loader without fabricating a persisted column.
  Future<ComicPage> getTargetPage(
    SourceExplore entry,
    Map<String, Object?> target,
    int page, {
    Map<String, Object?> filters = const {},
    List<SearchFilter>? filterGroups,
    String? cursor,
    ComicSeekRequest? seek,
  }) async {
    _check(entry);
    final plugin = await _sources.load(entry.sourceId);
    if (page < 1) {
      throw const SourceException('invalidData', 'Invalid list page');
    }
    final groups =
        filterGroups ??
        await plugin.listFilters(target, fallback: entry.filterGroups);
    final data = await plugin.call('getList', {
      'target': target,
      ...plugin.pageArguments(
        'getList',
        page,
        cursor: cursor,
        seek: seek?.toJson(),
      ),
      'filters': sourceFilterValues(groups, filters),
    }) as Map;
    _check(entry);
    return ComicPage.fromJson(
      entry.sourceId,
      data,
      pagination: plugin.pagination('getList'),
    );
  }

  Future<ComicPage> getPage(
    SourceExplore entry,
    int page, {
    Map<String, Object?>? filters,
    List<SearchFilter>? filterGroups,
    String? cursor,
    ComicSeekRequest? seek,
    bool forceRefresh = false,
  }) async {
    _check(entry);
    final selections = filters ?? preferences.filtersFor(entry);
    final key = seek == null
        ? _pageKey(entry, page, selections, cursor)
        : _key(entry, ['seek', entry.target, selections, seek.toJson()]);
    final cached = _cache.list(key);
    if (!forceRefresh && cached != null) {
      return ComicPage.fromJson(
        entry.sourceId,
        cached,
        pagination: cached['pagination'] as String,
      );
    }
    final inflightKey = forceRefresh ? 'refresh:$key' : key;
    return _pageLoads.putIfAbsent(inflightKey, () {
      late final Future<ComicPage> request;
      request =
          _fetchPage(
            entry,
            page,
            key: key,
            selections: selections,
            filterGroups: filterGroups,
            cursor: cursor,
            seek: seek,
            forceRefresh: forceRefresh,
          ).whenComplete(() {
            if (identical(_pageLoads[inflightKey], request)) {
              _pageLoads.remove(inflightKey);
            }
          });
      return request;
    });
  }

  Future<ComicPage> _fetchPage(
    SourceExplore entry,
    int page, {
    required String key,
    required Map<String, Object?> selections,
    List<SearchFilter>? filterGroups,
    String? cursor,
    ComicSeekRequest? seek,
    required bool forceRefresh,
  }) async {
    final plugin = await _sources.load(entry.sourceId);
    final dynamicFilters = plugin.supports('getListFilters');
    final groups = dynamicFilters
        ? (filterGroups ?? await plugin.listFilters(entry.target))
        : entry.filterGroups;
    final choices = {...entry.filters, ...selections};
    final data = await plugin.call('getList', {
      'target': entry.target,
      ...plugin.pageArguments(
        'getList',
        page,
        cursor: cursor,
        seek: seek?.toJson(),
      ),
      'filters': dynamicFilters
          ? sourceFilterValues(groups, choices)
          : {...entry.filters, ...sourceFilterValues(groups, choices)},
    }) as Map;
    _check(entry);
    final result = ComicPage.fromJson(
      entry.sourceId,
      data,
      pagination: plugin.pagination('getList'),
    );
    if (forceRefresh &&
        entry.pagination != 'cursor' &&
        page == 1 &&
        cursor == null) {
      final group = _key(entry, ['page', entry.target, selections]);
      final prefix = group.substring(0, group.length - 2);
      _cache.invalidateLists((candidate) => candidate.startsWith('$prefix,'));
    }
    _cache.putList(key, entry.sourceId, {
      'items': [for (final comic in result.items) comic.toJson()],
      'pagination': result.pagination,
      'totalPages': result.totalPages,
      'nextCursor': result.nextCursor,
      'prevCursor': result.prevCursor,
      'position': result.position,
      'seek': data['seek'],
      'singlePage': result.singlePage,
    });
    return result;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_ownsCache) _cache.close();
    preferences.dispose();
  }
}
