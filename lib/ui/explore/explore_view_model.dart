import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/data/repositories/explore_repository.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

final exploreViewModelProvider =
    NotifierProvider<ExploreViewModel, ExploreViewState>(ExploreViewModel.new);

class ExploreViewState {
  const ExploreViewState({
    this.entries = const [],
    this.selectedKey,
    this.tabs = const {},
    this.groups = const [],
    this.filters = const {},
  });
  final List<SourceExplore> entries;
  final String? selectedKey;
  final Map<String, ComicPaginationState> tabs;
  final List<SearchFilter> groups;
  final Map<String, Object?> filters;
  ComicPaginationState? get selected => tabs[selectedKey];
}

class ExploreViewModel extends Notifier<ExploreViewState> {
  ExploreRepository? _catalog;
  final _pagination = <String, ComicPaginationViewModel>{};
  final _groups = <String, List<SearchFilter>>{};
  final _filters = <String, Map<String, Object?>>{};
  final _tabs = <String, ComicPaginationState>{};
  final _requests = <String, int>{};
  final _refreshing = <String>{};
  bool _active = true;
  int _epoch = 0;

  @override
  ExploreViewState build() {
    _epoch++;
    // Previous async values may already have released their resources.
    final catalog = ref.watch(exploreRepositoryProvider).unwrapPrevious().value;
    _catalog = catalog;
    ref.onDispose(() {
      _epoch++;
      for (final pagination in _pagination.values) {
        pagination.dispose();
      }
      _pagination.clear();
      _tabs.clear();
      _groups.clear();
      _filters.clear();
      _requests.clear();
    });
    if (catalog == null) return const ExploreViewState();
    catalog.preferences.addListener(_reconcile);
    ref.onDispose(() => catalog.preferences.removeListener(_reconcile));
    _scheduleLoad();
    return ExploreViewState(
      entries: catalog.entries,
      selectedKey: catalog.entries.firstOrNull?.key,
    );
  }

  void _publish([String? selected]) {
    final key = selected ?? state.selectedKey;
    state = ExploreViewState(
      entries: _catalog!.entries,
      selectedKey: key,
      tabs: Map.of(_tabs),
      groups: _groups[key] ?? const [],
      filters: _filters[key] ?? const {},
    );
  }

  void _scheduleLoad() => scheduleMicrotask(() {
    if (ref.mounted && _active && state.selectedKey != null) {
      select(state.selectedKey!);
    }
  });

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) _scheduleLoad();
  }

  void _reconcile() {
    final entries = _catalog!.entries;
    for (final previous in state.entries) {
      final current = entries.where((e) => e.key == previous.key).firstOrNull;
      if (current == null ||
          current.revision != previous.revision ||
          (_filters.containsKey(previous.key) &&
              jsonEncode(
                    _catalog!.preferences.filtersFor(
                      current,
                      groups: _groups[previous.key],
                    ),
                  ) !=
                  jsonEncode(_filters[previous.key]))) {
        _discard(previous.key);
      }
    }
    final selected = entries.any((e) => e.key == state.selectedKey)
        ? state.selectedKey
        : entries.firstOrNull?.key;
    state = ExploreViewState(
      entries: entries,
      selectedKey: selected,
      tabs: Map.of(_tabs),
      groups: _groups[selected] ?? const [],
      filters: _filters[selected] ?? const {},
    );
    if (_active) _scheduleLoad();
  }

  void _discard(String key) {
    _requests[key] = (_requests[key] ?? 0) + 1;
    _pagination.remove(key)?.dispose();
    _tabs.remove(key);
    _groups.remove(key);
    _filters.remove(key);
  }

  void select(String key) {
    final entry = state.entries.where((e) => e.key == key).firstOrNull;
    if (entry == null) return;
    _publish(key);
    if (_active && !entry.hasHome) {
      if (!_tabs.containsKey(key)) {
        unawaited(_prepare(entry));
      } else if (entry.pagination != 'cursor' &&
          _catalog!.pageStale(entry, filters: _filters[key]) &&
          _tabs[key]?.loading != true) {
        unawaited(refresh());
      }
    }
  }

  Future<void> _prepare(SourceExplore entry) async {
    final key = entry.key;
    _discard(key);
    final request = _requests[key];
    final epoch = _epoch;
    _tabs[key] = const ComicPaginationState(loading: true);
    _publish();
    try {
      final groups = await _catalog!.getFilters(entry);
      if (!ref.mounted || epoch != _epoch || _requests[key] != request) return;
      _groups[key] = groups;
      _filters[key] = _catalog!.preferences.filtersFor(entry, groups: groups);
      _start(entry);
    } catch (error, stack) {
      if (ref.mounted && epoch == _epoch && _requests[key] == request) {
        ref
            .read(appLogProvider)
            .failure(
              'explore',
              'Load explore filters failed',
              error,
              stack,
              sourceId: entry.sourceId,
              sourceName: entry.manifest.name,
            );
        _tabs[key] = ComicPaginationState(error: '加载筛选失败：$error');
        _publish();
      }
    }
  }

  void _start(SourceExplore entry) {
    final key = entry.key;
    _pagination.remove(key)?.dispose();
    final groups = _groups[key]!;
    final filters = _filters[key]!;
    final pagination = ComicPaginationViewModel(
      (page) => _catalog!.getPage(
        entry,
        page,
        filters: _filters[key] ?? filters,
        filterGroups: _groups[key] ?? groups,
        forceRefresh: _refreshing.contains(key),
      ),
      onError: (error, stack) => ref
          .read(appLogProvider)
          .failure(
            'explore',
            'Load explore list failed',
            error,
            stack,
            sourceId: entry.sourceId,
            sourceName: entry.manifest.name,
          ),
      retainOnRefresh: true,
      cursorCache: _catalog!.listCache(entry, filters),
      fetchSeek: entry.pagination == 'cursor'
          ? (seek) => _catalog!.getPage(
              entry,
              1,
              seek: seek,
              filters: filters,
              filterGroups: groups,
            )
          : null,
      fetchCursor: entry.pagination == 'cursor'
          ? (cursor) => _catalog!.getPage(
              entry,
              1,
              cursor: cursor,
              filters: _filters[key] ?? filters,
              filterGroups: _groups[key] ?? groups,
              forceRefresh: _refreshing.contains(key),
            )
          : null,
    );
    _pagination[key] = pagination;
    pagination.addListener(() {
      if (!ref.mounted || !identical(_pagination[key], pagination)) return;
      _tabs[key] = pagination.state;
      _publish();
    });
    unawaited(() async {
      await pagination.load();
      if (ref.mounted &&
          identical(_pagination[key], pagination) &&
          entry.pagination != 'cursor' &&
          _catalog!.pageStale(entry, filters: filters) &&
          pagination.state.current != null) {
        await _refresh(entry);
      }
    }());
  }

  void setFilters(Map<String, Object?> values) {
    final entry = state.entries
        .where((e) => e.key == state.selectedKey)
        .firstOrNull;
    if (entry == null || state.selected?.loading == true) return;
    final groups = _groups[entry.key] ?? const <SearchFilter>[];
    _catalog!.preferences.setFilters(entry, values, groups: groups);
    _groups[entry.key] = groups;
    _filters[entry.key] = _catalog!.preferences.filtersFor(
      entry,
      groups: groups,
    );
    _start(entry);
  }

  ComicPaginationViewModel? get _selected => _pagination[state.selectedKey];
  Future<void> next() async => await _selected?.next();
  Future<void> previous() async => await _selected?.previous();
  Future<void> jumpTo(int page) async => await _selected?.jumpTo(page);
  Future<void> seek(ComicSeekRequest request) async =>
      await _selected?.seek(request);
  Future<void> refresh() async {
    final entry = state.entries
        .where((e) => e.key == state.selectedKey)
        .firstOrNull;
    if (entry != null && !entry.hasHome) {
      if (_pagination[entry.key] == null) {
        await _prepare(entry);
      } else {
        await _refresh(entry);
      }
    }
  }

  Future<void> _refresh(SourceExplore entry) async {
    final key = entry.key;
    final pagination = _pagination[key];
    if (pagination == null ||
        pagination.state.loading ||
        !_refreshing.add(key)) {
      return;
    }
    final old = pagination.state;
    _tabs[key] = ComicPaginationState(
      pages: old.pages,
      index: old.index,
      totalPages: old.totalPages,
      pagination: old.pagination,
      generation: old.generation,
      loading: true,
    );
    _publish();
    final catalog = _catalog!;
    try {
      final groups = await catalog.getFilters(entry, forceRefresh: true);
      if (!ref.mounted || !identical(_pagination[key], pagination)) return;
      _groups[key] = groups;
      _filters[key] = catalog.preferences.filtersFor(entry, groups: groups);
      await pagination.refresh();
    } catch (error, stack) {
      if (!ref.mounted || !identical(_pagination[key], pagination)) return;
      ref
          .read(appLogProvider)
          .failure(
            'explore',
            'Refresh explore failed',
            error,
            stack,
            sourceId: entry.sourceId,
            sourceName: entry.manifest.name,
          );
      final old = pagination.state;
      _tabs[key] = ComicPaginationState(
        pages: old.pages,
        index: old.index,
        totalPages: old.totalPages,
        pagination: old.pagination,
        generation: old.generation,
        error: '刷新失败：$error',
      );
      _publish();
    } finally {
      _refreshing.remove(key);
    }
  }

  Future<void> retry() async {
    if (_selected == null || _selected!.state.error == null) {
      await refresh();
    } else {
      await _selected!.retry();
    }
  }
}
