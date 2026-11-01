import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../services/comics/pagination.dart';
import '../../services/search/search.dart';

typedef SearchRequest = ({String query, bool resolveInput});
final searchControllerProvider = NotifierProvider.autoDispose
    .family<SearchController, SearchState, SearchRequest>(
      SearchController.new,
      dependencies: [comicsProvider],
    );

class SearchState {
  const SearchState({
    required this.query,
    this.sourceId,
    this.revision,
    this.pagination = const ComicPaginationState(),
    this.directResult,
  });
  final String query;
  final String? sourceId;
  final String? revision;
  final ComicPaginationState pagination;
  final ComicSummary? directResult;
}

class SearchController extends Notifier<SearchState> {
  SearchController(this.initial);
  final SearchRequest initial;
  SearchService? _catalog;
  ComicPaginationService? _pagination;
  bool _applyingSelection = false;
  late bool _resolveEnabled;
  int _request = 0;

  @override
  SearchState build() {
    final catalog = ref.watch(searchCatalogProvider).value;
    _catalog = catalog;
    _resolveEnabled = initial.resolveInput;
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
            selected?.revision != state.revision) {
          _reset(state.query);
        }
      }

      catalog.model.addListener(changed);
      ref.onDispose(() => catalog.model.removeListener(changed));
      scheduleMicrotask(() {
        if (ref.mounted && identical(_catalog, catalog)) _reset(initial.query);
      });
    }
    return SearchState(query: initial.query);
  }

  void _reset(String query) {
    final request = ++_request;
    _pagination?.dispose();
    _pagination = null;
    final catalog = _catalog;
    final selected = catalog?.selected;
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
    final filters = catalog.filtersFor(selected.id);
    bool current() =>
        ref.mounted &&
        request == _request &&
        catalog.selected?.id == selected.id &&
        catalog.selected?.revision == selected.revision;
    unawaited(() async {
      try {
        if (_resolveEnabled) {
          final comics = ref.read(comicsProvider);
          final identity = await comics.resolveInput(selected.id, query);
          if (!current()) return;
          if (identity != null) {
            final details = await comics.detailsByIdentity(identity);
            if (!current()) return;
            state = SearchState(
              query: query,
              sourceId: selected.id,
              revision: selected.revision,
              directResult: details.summary,
              pagination: ComicPaginationState(generation: generation),
            );
            return;
          }
        }
        if (!current()) return;
        final pagination = ComicPaginationService(
          (page) => catalog.getPage(selected.id, query, page, filters: filters),
          generation: generation,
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
      } catch (error) {
        if (current()) {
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
    _resolveEnabled = true;
    _reset(query);
  }

  Future<void> next() async => await _pagination?.next();
  Future<void> previous() async => await _pagination?.previous();
  Future<void> jumpTo(int page) async => await _pagination?.jumpTo(page);
  Future<void> refresh() async => _reset(state.query);
  Future<void> retry() async {
    if (_pagination == null) {
      _reset(state.query);
    } else {
      await _pagination!.retry();
    }
  }
}
