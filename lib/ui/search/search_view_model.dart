import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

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
  List<SearchFilter>? _filterGroups;
  Map<String, Object?>? _sessionFilters;
  String? _sessionSourceId;

  Map<String, Object?> get currentFilters => _filterSnapshot;
  List<SearchFilter>? get currentFilterGroups => _filterGroups;

  void seedSessionFilters(
    String? sourceId, {
    Map<String, Object?>? filters,
    List<SearchFilter>? filterGroups,
  }) {
    if (sourceId == null) return;
    if (filters != null) {
      _sessionSourceId = sourceId;
      _sessionFilters = Map<String, Object?>.of(filters);
    }
    if (filterGroups != null) {
      _sessionSourceId = sourceId;
      _filterGroups = filterGroups;
    }
  }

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
                !selected.dynamicFilters &&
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
    if (selected == null || selected.id != _sessionSourceId) {
      _sessionFilters = null;
      _filterGroups = null;
      _sessionSourceId = selected?.id;
    }
    _filterSnapshot = selected == null
        ? const {}
        : selected.dynamicFilters
        ? (_sessionFilters ??
              sourceFilterValues(_filterGroups ?? selected.filters, const {}))
        : catalog!.filtersFor(selected.id);
    final generation = state.pagination.generation + 1;
    state = SearchState(
      query: query,
      sourceId: selected?.id,
      revision: selected?.revision,
      pagination: ComicPaginationState(
        generation: generation,
        loading: selected != null && query.isEmpty == false,
      ),
    );
    if (catalog == null || selected == null || query.isEmpty) return;
    bool current() =>
        ref.mounted &&
        request == _request &&
        catalog.selected?.id == selected.id &&
        catalog.selected?.revision == selected.revision;
    unawaited(() async {
      try {
        if (!current()) return;
        List<SearchFilter>? activeGroups = _filterGroups;
        Map<String, Object?> filters = _filterSnapshot;
        if (selected.dynamicFilters) {
          activeGroups ??= await catalog.loadFilters(selected.id);
          if (!current()) return;
          _filterGroups = activeGroups;
          filters = sourceFilterValues(
            activeGroups,
            _sessionFilters ?? const {},
          );
          _sessionFilters ??= Map<String, Object?>.of(filters);
          _filterSnapshot = filters;
        }
        final pagination = ComicPaginationViewModel(
          (page) => catalog.getPage(
            selected.id,
            query,
            page,
            filters: filters,
            filterGroups: activeGroups,
          ),
          onError: (error, stack) => ref
              .read(appLogProvider)
              .error(
                'search',
                'Search comics failed',
                error: error,
                stack: stack,
                sourceId: selected.id,
              ),
          generation: generation,
          cursorCache: catalog.listCache(selected, query, filters),
          fetchSeek: selected.pagination == 'cursor'
              ? (seek) => catalog.getPage(
                  selected.id,
                  query,
                  1,
                  filters: filters,
                  filterGroups: activeGroups,
                  seek: seek,
                )
              : null,
          fetchCursor: selected.pagination == 'cursor'
              ? (cursor) => catalog.getPage(
                  selected.id,
                  query,
                  1,
                  filters: filters,
                  filterGroups: activeGroups,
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
              .error(
                'search',
                'Prepare search failed',
                error: error,
                stack: stack,
                sourceId: selected.id,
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

  void search(
    String query, {
    String? sourceId,
    Map<String, Object?>? filters,
    List<SearchFilter>? filterGroups,
  }) {
    query = query.trim();
    final catalog = _catalog;
    if (query.isEmpty || catalog == null) return;
    _applyingSelection = true;
    try {
      if (sourceId != null) {
        final target = catalog.entries
            .where((entry) => entry.id == sourceId)
            .firstOrNull;
        if (target == null) return;
        if (target.dynamicFilters) {
          catalog.select(sourceId);
          _sessionSourceId = sourceId;
          _filterGroups =
              filterGroups ??
              (sourceId == _sessionSourceId ? _filterGroups : null);
          _sessionFilters = Map<String, Object?>.of(filters ?? const {});
        } else if (!catalog.applySelection(sourceId, filters ?? const {})) {
          return;
        }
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
