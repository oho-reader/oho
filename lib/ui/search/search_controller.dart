import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/comics/pagination.dart';
import '../../services/search/search.dart';

final searchControllerProvider = NotifierProvider.autoDispose
    .family<SearchController, SearchState, String>(
      SearchController.new,
      dependencies: [searchCatalogProvider],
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

class SearchController extends Notifier<SearchState> {
  SearchController(this.initial);
  final String initial;
  SearchService? _catalog;
  ComicPaginationService? _pagination;
  bool _applyingSelection = false;
  int _request = 0;
  Map<String, Object?> _filterSnapshot = const {};

  @override
  SearchState build() {
    final catalog = ref.watch(searchCatalogProvider).value;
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

      catalog.model.addListener(changed);
      ref.onDispose(() => catalog.model.removeListener(changed));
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
        final pagination = ComicPaginationService(
          (page) => catalog.getPage(selected.id, query, page, filters: filters),
          generation: generation,
          cursorCache: catalog.cache?.cursorList([
            selected.id,
            selected.revision,
            'search',
            query,
            filters,
          ]),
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
