import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/explore.dart';
import '../../models/sources.dart';

final exploreCatalogProvider = FutureProvider<ExploreCatalog?>((ref) async {
  final sources = ref.watch(sourceCatalogProvider);
  if (sources == null) return null;
  final catalog = await ExploreCatalog.load(sources);
  if (!ref.mounted) {
    catalog.dispose();
    return null;
  }
  ref.onDispose(catalog.dispose);
  return catalog;
});

/// Retained across shell navigation, without persisting fetched pages to disk.
final exploreControllerProvider =
    NotifierProvider<ExploreController, ExploreViewState>(
      ExploreController.new,
    );

class ExploreTabState {
  const ExploreTabState({
    this.pages = const [],
    this.index = 0,
    this.loading = false,
    this.error,
    this.failedIndex,
    this.refreshFailed = false,
    this.generation = 0,
  });

  final List<ExplorePageData> pages;
  final int index;
  final bool loading;
  final String? error;
  final int? failedIndex;
  final bool refreshFailed;
  final int generation;
  ExplorePageData? get current => pages.isEmpty ? null : pages[index];
  bool get canNext =>
      !loading &&
      current?.nextCursor != null &&
      (current!.totalPages == null || index + 1 < current!.totalPages!);
}

class ExploreViewState {
  const ExploreViewState({
    this.entries = const [],
    this.selectedKey,
    this.tabs = const {},
  });

  final List<SourceExplore> entries;
  final String? selectedKey;
  final Map<String, ExploreTabState> tabs;
  ExploreTabState? get selected => tabs[selectedKey];
}

class ExploreController extends Notifier<ExploreViewState> {
  ExploreCatalog? _catalog;
  bool _active = true;

  /// Catalog changes may arrive after this page was removed or covered.
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) _scheduleLoad();
  }

  void _scheduleLoad() {
    scheduleMicrotask(() {
      if (!ref.mounted || !_active) return;
      final key = state.selectedKey;
      if (key == null) return;
      final tab = state.tabs[key];
      if (tab == null) {
        select(key);
      } else if (tab.error != null && !tab.loading) {
        unawaited(retry());
      }
    });
  }

  @override
  ExploreViewState build() {
    ref.onCancel(() => setActive(false));
    ref.onResume(() => setActive(true));
    final catalog = ref.watch(exploreCatalogProvider).value;
    _catalog = catalog;
    if (catalog == null) return const ExploreViewState();
    void changed() => _reconcile();
    catalog.addListener(changed);
    ref.onDispose(() => catalog.removeListener(changed));
    final entries = catalog.entries;
    final selected = entries.firstOrNull?.key;
    if (selected != null) _scheduleLoad();
    return ExploreViewState(entries: entries, selectedKey: selected);
  }

  void _reconcile() {
    final entries = _catalog!.entries;
    final previous = {for (final entry in state.entries) entry.key: entry};
    final tabs = {
      for (final entry in entries)
        if (previous[entry.key]?.revision == entry.revision &&
            state.tabs.containsKey(entry.key))
          entry.key: state.tabs[entry.key]!,
    };
    final selected = entries.any((entry) => entry.key == state.selectedKey)
        ? state.selectedKey
        : entries.firstOrNull?.key;
    state = ExploreViewState(
      entries: entries,
      selectedKey: selected,
      tabs: tabs,
    );
    if (_active && selected != null && !tabs.containsKey(selected)) {
      _scheduleLoad();
    }
  }

  void select(String key) {
    if (!state.entries.any((entry) => entry.key == key)) return;
    state = ExploreViewState(
      entries: state.entries,
      selectedKey: key,
      tabs: state.tabs,
    );
    if (_active && !state.tabs.containsKey(key)) unawaited(_fetch(key, 0));
  }

  void _put(String key, ExploreTabState tab) {
    state = ExploreViewState(
      entries: state.entries,
      selectedKey: state.selectedKey,
      tabs: {...state.tabs, key: tab},
    );
  }

  Future<void> next() async {
    final key = state.selectedKey;
    final tab = state.selected;
    if (key == null || tab == null || !tab.canNext) {
      return;
    }
    final nextIndex = tab.index + 1;
    if (nextIndex < tab.pages.length) {
      _put(
        key,
        ExploreTabState(
          pages: tab.pages,
          index: nextIndex,
          generation: tab.generation,
        ),
      );
    } else {
      await _fetch(key, nextIndex);
    }
  }

  void previous() {
    final key = state.selectedKey;
    final tab = state.selected;
    if (key == null || tab == null || tab.loading || tab.index == 0) return;
    _put(
      key,
      ExploreTabState(
        pages: tab.pages,
        index: tab.index - 1,
        generation: tab.generation,
      ),
    );
  }

  Future<void> refresh() async {
    final key = state.selectedKey;
    if (key != null) await _fetch(key, 0, refresh: true);
  }

  Future<void> retry() async {
    final key = state.selectedKey;
    final tab = state.selected;
    if (key != null && tab?.failedIndex != null) {
      await _fetch(key, tab!.failedIndex!, refresh: tab.refreshFailed);
    }
  }

  Future<void> _fetch(String key, int index, {bool refresh = false}) async {
    final entry = state.entries.where((entry) => entry.key == key).firstOrNull;
    final catalog = _catalog;
    final old = state.tabs[key] ?? const ExploreTabState();
    if (entry == null || catalog == null || old.loading) return;
    final loading = ExploreTabState(
      pages: old.pages,
      index: old.index,
      loading: true,
      generation: old.generation,
    );
    _put(key, loading);
    bool isCurrent() => ref.mounted && identical(state.tabs[key], loading);
    try {
      final cursor = index == 0 ? null : old.pages[index - 1].nextCursor;
      var page = await catalog.getPage(entry, cursor);
      if (!isCurrent()) return;
      final previous = refresh
          ? <ExplorePageData>[]
          : old.pages.take(index).toList();
      final seen = {
        for (final cached in previous)
          for (final comic in cached.items) comic.id,
      };
      // A broken source must not turn one page into an unbounded sequence of
      // duplicates. Empty or entirely repeated results end the existing list.
      if (previous.isNotEmpty &&
          page.items.every((comic) => seen.contains(comic.id))) {
        _put(
          key,
          ExploreTabState(
            pages: [
              for (var i = 0; i < previous.length; i++)
                ExplorePageData(
                  items: previous[i].items,
                  nextCursor: i == previous.length - 1
                      ? null
                      : previous[i].nextCursor,
                  totalPages: previous.length,
                ),
            ],
            index: old.index,
            generation: old.generation,
          ),
        );
        return;
      }
      final total = page.totalPages ?? previous.firstOrNull?.totalPages;
      final usedCursors = previous.map((cached) => cached.nextCursor).toSet();
      final ended =
          page.items.isEmpty ||
          page.nextCursor == null ||
          (total != null && index + 1 >= total) ||
          usedCursors.contains(page.nextCursor);
      page = ExplorePageData(
        items: page.items,
        nextCursor: ended ? null : page.nextCursor,
        totalPages: ended ? index + 1 : total,
      );
      _put(
        key,
        ExploreTabState(
          pages: [
            for (final cached in previous)
              ExplorePageData(
                items: cached.items,
                nextCursor: cached.nextCursor,
                totalPages: page.totalPages,
              ),
            page,
          ],
          index: index,
          generation: old.generation + (refresh ? 1 : 0),
        ),
      );
    } catch (error) {
      if (!isCurrent()) return;
      _put(
        key,
        ExploreTabState(
          pages: old.pages,
          index: old.index,
          error: '$error',
          failedIndex: index,
          refreshFailed: refresh,
          generation: old.generation,
        ),
      );
    }
  }
}
