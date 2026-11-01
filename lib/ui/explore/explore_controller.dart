import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/comics/pagination.dart';
import '../../services/explore/explore.dart';
import '../../models/sources/sources.dart';

final exploreControllerProvider =
    NotifierProvider<ExploreController, ExploreViewState>(
      ExploreController.new,
    );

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

class ExploreController extends Notifier<ExploreViewState> {
  ExploreService? _catalog;
  final _pagination = <String, ComicPaginationService>{};
  final _groups = <String, List<SearchFilter>>{};
  final _filters = <String, Map<String, Object?>>{};
  final _tabs = <String, ComicPaginationState>{};
  final _requests = <String, int>{};
  bool _active = true;
  int _epoch = 0;

  @override
  ExploreViewState build() {
    _epoch++;
    final catalog = ref.watch(exploreCatalogProvider).value;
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
    catalog.model.addListener(_reconcile);
    ref.onDispose(() => catalog.model.removeListener(_reconcile));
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
      if (!entries.any(
        (e) => e.key == previous.key && e.revision == previous.revision,
      )) {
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
    if (_active && !entry.hasHome && !_tabs.containsKey(key)) {
      unawaited(_prepare(entry));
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
      _filters[key] = _catalog!.model.filtersFor(entry, groups: groups);
      _start(entry);
    } catch (error) {
      if (ref.mounted && epoch == _epoch && _requests[key] == request) {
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
    final pagination = ComicPaginationService(
      (page) => _catalog!.getPage(
        entry,
        page,
        filters: filters,
        filterGroups: groups,
      ),
      fetchCursor: entry.pagination == 'cursor'
          ? (cursor) => _catalog!.getPage(
              entry,
              1,
              cursor: cursor,
              filters: filters,
              filterGroups: groups,
            )
          : null,
    );
    _pagination[key] = pagination;
    pagination.addListener(() {
      if (!ref.mounted || !identical(_pagination[key], pagination)) return;
      _tabs[key] = pagination.state;
      _publish();
    });
    unawaited(pagination.load());
  }

  void setFilters(Map<String, Object?> values) {
    final entry = state.entries
        .where((e) => e.key == state.selectedKey)
        .firstOrNull;
    if (entry == null || state.selected?.loading == true) return;
    final groups = _groups[entry.key] ?? const <SearchFilter>[];
    _catalog!.model.setFilters(entry, values, groups: groups);
    _filters[entry.key] = _catalog!.model.filtersFor(entry, groups: groups);
    _start(entry);
  }

  ComicPaginationService? get _selected => _pagination[state.selectedKey];
  Future<void> next() async => await _selected?.next();
  Future<void> previous() async => await _selected?.previous();
  Future<void> jumpTo(int page) async => await _selected?.jumpTo(page);
  Future<void> refresh() async {
    final entry = state.entries
        .where((e) => e.key == state.selectedKey)
        .firstOrNull;
    if (entry != null && !entry.hasHome) await _prepare(entry);
  }

  Future<void> retry() async {
    if (_selected == null) {
      await refresh();
    } else {
      await _selected!.retry();
    }
  }
}
