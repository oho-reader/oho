import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/explore/explore.dart';
import '../source/catalog.dart';
import '../../models/comics/comics.dart';
import '../comics/pagination.dart';
import '../comics/cache.dart';
export '../../models/explore/explore.dart';

class ExploreService implements Listenable {
  ExploreService(this._sources, this.model, {ComicCache? cache})
    : cache = cache ?? ComicCache(),
      _ownsCache = cache == null;
  final ComicCache cache;
  final bool _ownsCache;
  final SourceService _sources;

  /// Ownership of the injected model transfers to this service.
  final ExploreCatalogModel model;
  bool _disposed = false;
  String _key(SourceExplore entry, Object query) => jsonEncode([
    entry.sourceId,
    entry.key,
    entry.revision,
    _canonical(query),
  ]);

  Object? _canonical(Object? value) {
    if (value is Map) {
      return {
        for (final key in value.keys.cast<String>().toList()..sort())
          key: _canonical(value[key]),
      };
    }
    if (value is List) return value.map(_canonical).toList();
    return value;
  }

  String _homeKey(SourceExplore entry) => _key(entry, ['home', entry.target]);
  bool homeStale(SourceExplore entry) => cache.stale(_homeKey(entry));

  List<ExploreSection>? cachedHome(SourceExplore entry) {
    final snapshot = cache.list(_homeKey(entry));
    if (snapshot == null) return null;
    return [
      for (final section in snapshot['sections'] as List)
        ExploreSection(entry.sourceId, {
          ...section as Map,
          'comics': [
            for (final id in section['comics'] as List)
              if (cache.summary(ComicIdentity(entry.sourceId, id as String))
                  case final comic?)
                comic.toJson(),
          ],
        }),
    ];
  }

  void _remember(String source, Iterable values) {
    for (final value in values) {
      cache.remember(source, value as Map);
    }
  }

  String _pageKey(
    SourceExplore entry,
    int page,
    Map<String, Object?> filters,
    String? cursor,
  ) => _key(entry, ['page', entry.target, filters, page, cursor]);
  bool pageStale(SourceExplore entry, {Map<String, Object?>? filters}) =>
      cache.stale(_pageKey(entry, 1, filters ?? model.filtersFor(entry), null));
  static const storageKey = ExploreCatalogModel.storageKey;
  List<SourceExplore> get entries => model.entries;
  List<SourceExplore> get _entries => model.entries;
  Future<void> get saved => model.saved;
  String? get error => model.error;
  Future<void> reorder(int oldIndex, int newIndex) =>
      model.reorder(oldIndex, newIndex);

  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);
  void _check(SourceExplore entry) {
    if (!_entries.any(
      (current) =>
          current.key == entry.key && current.revision == entry.revision,
    )) {
      throw const SourceException('notFound', '探索栏目已更改或不可用，请返回探索页');
    }
  }

  /// Explicit refresh; callers render cachedHome before refreshing stale data.
  /// Sources without getHome retain their first-page simple list.
  Future<List<ExploreSection>> getHome(SourceExplore entry) async {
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
    for (final section in data['sections'] as List) {
      _remember(entry.sourceId, (section as Map)['comics'] as List);
    }
    cache.putList(_homeKey(entry), entry.sourceId, {
      'sections': [
        for (final section in data['sections'] as List)
          {
            ...section as Map,
            'comics': [
              for (final comic in section['comics'] as List)
                (comic as Map)['id'],
            ],
          },
      ],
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
    final cached = cache.list(key);
    if (!forceRefresh && cached != null) {
      return [
        for (final group in cached['groups'] as List)
          SearchFilter(Map<String, Object?>.from(group as Map)),
      ];
    }
    final result = await (await _sources.load(entry.sourceId))
        .listFilters(target ?? entry.target, fallback: entry.filterGroups);
    _check(entry);
    cache.putList(key, entry.sourceId, {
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
    final selections = filters ?? model.filtersFor(entry);
    final key = seek == null
        ? _pageKey(entry, page, selections, cursor)
        : _key(entry, ['seek', entry.target, selections, seek.toJson()]);
    final cached = cache.list(key);
    if (!forceRefresh && cached != null) {
      return ComicPage.fromJson(entry.sourceId, {
        ...cached,
        'items': [
          for (final id in cached['items'] as List)
            if (cache.summary(ComicIdentity(entry.sourceId, id as String))
                case final comic?)
              comic.toJson(),
        ],
      }, pagination: cached['pagination'] as String);
    }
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
    _remember(entry.sourceId, data['items'] as List);
    if (forceRefresh &&
        entry.pagination != 'cursor' &&
        page == 1 &&
        cursor == null) {
      final group = _key(entry, ['page', entry.target, selections]);
      final prefix = group.substring(0, group.length - 2);
      cache.invalidateLists((candidate) => candidate.startsWith('$prefix,'));
    }
    cache.putList(key, entry.sourceId, {
      'items': [for (final comic in result.items) comic.id],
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
    if (_ownsCache) cache.close();
    model.dispose();
  }
}
