import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/domain/pagination.dart';

final searchViewModelProvider = NotifierProvider.autoDispose
    .family<SearchViewModel, SearchState, String>(
      SearchViewModel.new,
      dependencies: [searchRepositoryProvider, appLogProvider],
    );

class SearchState {
  const SearchState({
    required this.query,
    this.sourceId,
    this.revision,
    this.pagination = const ComicPaginationState(),
  });
  final String query;
  final String? sourceId;
  final String? revision;
  final ComicPaginationState pagination;
}

class SearchViewModel extends Notifier<SearchState> {
  SearchViewModel(this.initial);
  final String initial;
  SearchRepository? _catalog;
  ComicPaginationViewModel? _pagination;
  bool _applyingSelection = false;
  int _request = 0;
  Map<String, Object?> _filterSnapshot = const {};

  @override
  SearchState build() {
    final catalog = ref.watch(searchRepositoryProvider).unwrapPrevious().value;
    _catalog = catalog;
    ref.onDispose(() {
      _request++;
      _pagination?.dispose();
      _pagination = null;
    });
    if (catalog != null) {
      void changed() {
        if (_applyingSelection) return;
        final selected = catalog.selected;
        if (selected?.id != state.sourceId ||
            selected?.revision != state.revision ||
            (selected != null &&
                jsonEncode(catalog.filtersFor(selected.id)) !=
                    jsonEncode(_filterSnapshot))) {
          _reset(state.query);
        }
      }

      catalog.addListener(changed);
      ref.onDispose(() => catalog.removeListener(changed));
      scheduleMicrotask(() {
        if (ref.mounted && identical(_catalog, catalog)) _reset(initial);
      });
    }
    return SearchState(query: initial);
  }

  void _reset(String query) {
    final request = ++_request;
    _pagination?.dispose();
    _pagination = null;
    final catalog = _catalog;
    final selected = catalog?.selected;
    _filterSnapshot = selected == null
        ? const {}
        : catalog!.filtersFor(selected.id);
    final generation = state.pagination.generation + 1;
    state = SearchState(
      query: query,
      sourceId: selected?.id,
      revision: selected?.revision,
      pagination: ComicPaginationState(
        generation: generation,
        loading: selected != null && query.isNotEmpty,
      ),
    );
    if (catalog == null || selected == null || query.isEmpty) return;
    final filters = _filterSnapshot;
    bool current() =>
        ref.mounted &&
        request == _request &&
        catalog.selected?.id == selected.id &&
        catalog.selected?.revision == selected.revision;
    unawaited(() async {
      try {
        if (!current()) return;
        final pagination = ComicPaginationViewModel(
          (page) => catalog.getPage(selected.id, query, page, filters: filters),
          onError: (error, stack) => ref
              .read(appLogProvider)
              .failure(
                'search',
                'Search comics failed',
                error,
                stack,
                sourceId: selected.id,
                sourceName: selected.name,
              ),
          generation: generation,
          cursorCache: catalog.listCache(selected, query, filters),
          fetchSeek: selected.pagination == 'cursor'
              ? (seek) => catalog.getPage(
                  selected.id,
                  query,
                  1,
                  filters: filters,
                  seek: seek,
                )
              : null,
          fetchCursor: selected.pagination == 'cursor'
              ? (cursor) => catalog.getPage(
                  selected.id,
                  query,
                  1,
                  filters: filters,
                  cursor: cursor,
                )
              : null,
        );
        _pagination = pagination;
        void publish() {
          if (!current() || !identical(_pagination, pagination)) return;
          state = SearchState(
            query: query,
            sourceId: selected.id,
            revision: selected.revision,
            pagination: pagination.state,
          );
        }

        pagination.addListener(publish);
        await pagination.load();
      } catch (error, stack) {
        if (current()) {
          ref
              .read(appLogProvider)
              .failure(
                'search',
                'Prepare search failed',
                error,
                stack,
                sourceId: selected.id,
                sourceName: selected.name,
              );
          state = SearchState(
            query: query,
            sourceId: selected.id,
            revision: selected.revision,
            pagination: ComicPaginationState(
              generation: generation,
              error: '$error',
            ),
          );
        }
      }
    }());
  }

  void search(String query, {String? sourceId, Map<String, Object?>? filters}) {
    query = query.trim();
    final catalog = _catalog;
    if (query.isEmpty || catalog == null) return;
    _applyingSelection = true;
    try {
      if (sourceId != null &&
          !catalog.applySelection(sourceId, filters ?? const {})) {
        return;
      }
      if (catalog.selected == null) return;
      catalog.record(query);
    } finally {
      _applyingSelection = false;
    }
    _reset(query);
  }

  Future<void> next() async => await _pagination?.next();
  Future<void> previous() async => await _pagination?.previous();
  Future<void> jumpTo(int page) async => await _pagination?.jumpTo(page);
  Future<void> seek(ComicSeekRequest request) async =>
      await _pagination?.seek(request);
  Future<void> refresh() async {
    if (_pagination == null) {
      _reset(state.query);
    } else {
      await _pagination!.refresh();
    }
  }

  Future<void> retry() async {
    if (_pagination == null) {
      _reset(state.query);
    } else {
      await _pagination!.retry();
    }
  }
}

final searchEntryViewModelProvider = Provider.autoDispose<SearchEntryViewModel>(
  (ref) => SearchEntryViewModel(
    ref.watch(searchRepositoryProvider).unwrapPrevious().value,
  ),
  dependencies: [searchRepositoryProvider],
);

/// Entry conditions and history are shared with results; input/focus stay local.
class SearchEntryViewModel {
  SearchEntryViewModel(this.catalog);
  final SearchRepository? catalog;
  String? prepareSearch(String input) {
    final query = input.trim();
    if (query.isEmpty || catalog?.selected == null) return null;
    catalog!.record(query);
    return query;
  }

  void select(String id) => catalog?.select(id);
  void setFilter(String key, Object? value) => catalog?.setFilter(key, value);
  void removeHistory(String query) => catalog?.removeHistory(query);
  void clearHistory() => catalog?.clearHistory();
}
