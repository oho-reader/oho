import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comic_pagination.dart';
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
    this.pagination = const ComicPaginationState(),
  });

  final String query;
  final String? sourceId;
  final String? revision;
  final ComicPaginationState pagination;
}

class SearchController extends Notifier<SearchState> {
  SearchController(this.initialQuery);
  final String initialQuery;
  SearchCatalog? _catalog;
  ComicPagination? _pagination;

  @override
  SearchState build() {
    final catalog = ref.watch(searchCatalogProvider).value;
    _catalog = catalog;
    ref.onDispose(() {
      _pagination?.dispose();
      _pagination = null;
    });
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
        if (ref.mounted && identical(_catalog, catalog)) _reset(initialQuery);
      });
    }
    return SearchState(query: initialQuery);
  }

  void _reset(String query) {
    _pagination?.dispose();
    _pagination = null;
    final catalog = _catalog;
    final selected = catalog?.selected;
    final generation = state.pagination.generation + 1;
    final pagination = selected == null || query.isEmpty
        ? null
        : ComicPagination(
            (cursor) => catalog!.getPage(selected.id, query, cursor),
            generation: generation,
          );
    _pagination = pagination;
    void publish() {
      state = SearchState(
        query: query,
        sourceId: selected?.id,
        revision: selected?.revision,
        pagination:
            pagination?.state ?? ComicPaginationState(generation: generation),
      );
    }

    pagination?.addListener(publish);
    publish();
    if (pagination != null) unawaited(pagination.load());
  }

  void search(String query) {
    query = query.trim();
    if (query.isEmpty || _catalog?.selected == null) return;
    _catalog!.record(query);
    _reset(query);
  }

  Future<void> next() async => await _pagination?.next();
  void previous() => _pagination?.previous();
  Future<void> refresh() async => await _pagination?.refresh();
  Future<void> retry() async => await _pagination?.retry();
}
