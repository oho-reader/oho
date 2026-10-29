import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/search.dart';

final searchCatalogProvider = FutureProvider<SearchCatalog?>((ref) async {
  final sources = ref.watch(sourceCatalogProvider);
  if (sources == null) return null;
  final catalog = await SearchCatalog.load(sources);
  if (!ref.mounted) {
    catalog.dispose();
    return null;
  }
  ref.onDispose(catalog.dispose);
  return catalog;
});

final searchControllerProvider = NotifierProvider.autoDispose
    .family<SearchController, SearchState, String>(SearchController.new);

class SearchState {
  const SearchState({
    required this.query,
    this.sourceId,
    this.revision,
    this.pages = const [],
    this.index = 0,
    this.loading = false,
    this.error,
    this.failedIndex,
    this.refreshFailed = false,
    this.generation = 0,
  });

  final String query;
  final String? sourceId;
  final String? revision;
  final List<SearchPageData> pages;
  final int index;
  final bool loading;
  final String? error;
  final int? failedIndex;
  final bool refreshFailed;
  final int generation;
  SearchPageData? get current => pages.isEmpty ? null : pages[index];
  bool get canNext => !loading && current?.nextCursor != null;
}

class SearchController extends Notifier<SearchState> {
  SearchController(this.initialQuery);
  final String initialQuery;
  SearchCatalog? _catalog;

  @override
  SearchState build() {
    final catalog = ref.watch(searchCatalogProvider).value;
    _catalog = catalog;
    if (catalog != null) {
      void changed() {
        final selected = catalog.selected;
        if (selected?.id == state.sourceId &&
            selected?.revision == state.revision) {
          return;
        }
        _reset(state.query);
      }

      catalog.addListener(changed);
      ref.onDispose(() => catalog.removeListener(changed));
      scheduleMicrotask(() {
        if (ref.mounted) _reset(initialQuery);
      });
    }
    return SearchState(query: initialQuery);
  }

  void _reset(String query) {
    final selected = _catalog?.selected;
    state = SearchState(
      query: query,
      sourceId: selected?.id,
      revision: selected?.revision,
      generation: state.generation + 1,
    );
    if (selected != null && query.isNotEmpty) unawaited(_fetch(0));
  }

  void search(String query) {
    query = query.trim();
    if (query.isEmpty || _catalog?.selected == null) return;
    _catalog!.record(query);
    _reset(query);
  }

  Future<void> next() async {
    if (!state.canNext) return;
    final nextIndex = state.index + 1;
    if (nextIndex < state.pages.length) {
      _put(pages: state.pages, index: nextIndex);
    } else {
      await _fetch(nextIndex);
    }
  }

  void previous() {
    if (state.loading || state.index == 0) return;
    _put(pages: state.pages, index: state.index - 1);
  }

  Future<void> refresh() async {
    if (state.loading || state.sourceId == null) return;
    await _fetch(0, refresh: true);
  }

  Future<void> retry() async {
    if (state.failedIndex != null) {
      await _fetch(state.failedIndex!, refresh: state.refreshFailed);
    }
  }

  void _put({
    required List<SearchPageData> pages,
    required int index,
    bool loading = false,
    String? error,
    int? failedIndex,
    bool refreshFailed = false,
    bool refreshed = false,
  }) {
    state = SearchState(
      query: state.query,
      sourceId: state.sourceId,
      revision: state.revision,
      pages: pages,
      index: index,
      loading: loading,
      error: error,
      failedIndex: failedIndex,
      refreshFailed: refreshFailed,
      generation: state.generation + (refreshed ? 1 : 0),
    );
  }

  Future<void> _fetch(int index, {bool refresh = false}) async {
    final catalog = _catalog;
    final old = state;
    if (catalog == null || old.sourceId == null || old.loading) return;
    _put(pages: old.pages, index: old.index, loading: true);
    final loading = state;
    bool isCurrent() => ref.mounted && identical(state, loading);
    try {
      final cursor = index == 0 ? null : old.pages[index - 1].nextCursor;
      var page = await catalog.getPage(old.sourceId!, old.query, cursor);
      if (!isCurrent()) return;
      final previous = refresh
          ? <SearchPageData>[]
          : old.pages.take(index).toList();
      final seen = {
        for (final cached in previous)
          for (final comic in cached.items) comic.id,
      };
      if (previous.isNotEmpty &&
          page.items.every((comic) => seen.contains(comic.id))) {
        _put(
          pages: [
            for (var i = 0; i < previous.length; i++)
              SearchPageData(
                items: previous[i].items,
                nextCursor: i == previous.length - 1
                    ? null
                    : previous[i].nextCursor,
                totalPages: previous.length,
              ),
          ],
          index: old.index,
        );
        return;
      }
      final total = page.totalPages ?? previous.firstOrNull?.totalPages;
      final usedCursors = previous.map((p) => p.nextCursor).toSet();
      final ended =
          page.items.isEmpty ||
          page.nextCursor == null ||
          (total != null && index + 1 >= total) ||
          usedCursors.contains(page.nextCursor);
      page = SearchPageData(
        items: page.items,
        nextCursor: ended ? null : page.nextCursor,
        totalPages: ended ? index + 1 : total,
      );
      _put(
        pages: [
          for (final cached in previous)
            SearchPageData(
              items: cached.items,
              nextCursor: cached.nextCursor,
              totalPages: page.totalPages,
            ),
          page,
        ],
        index: index,
        refreshed: refresh,
      );
    } catch (error) {
      if (!isCurrent()) return;
      _put(
        pages: old.pages,
        index: old.index,
        error: '$error',
        failedIndex: index,
        refreshFailed: refresh,
      );
    }
  }
}
