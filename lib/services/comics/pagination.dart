import 'package:flutter/foundation.dart';

import '../../models/comics/pagination.dart';
export '../../models/comics/pagination.dart';

/// Owns one transient comic list: sparse cached pages and direct page requests.
/// Replace and dispose the list when its query, source or revision changes.
/// Disposal invalidates outstanding results without cancelling source transport.
class ComicPaginationService implements Listenable {
  ComicPaginationService(
    this._fetchPage, {
    int generation = 0,
    ComicPaginationModel? model,
  }) : model = model ?? ComicPaginationModel(generation: generation);

  final ComicPaginationModel model;
  final Future<ComicPage> Function(int page) _fetchPage;
  bool _closed = false;
  bool _refreshFailed = false;

  ComicPaginationState get state => model.state;
  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);

  Future<void> load() async {
    if (state.pages.isEmpty && state.error == null) await _fetch(0);
  }

  Future<void> next() async {
    if (state.canNext) await jumpTo(state.index + 2);
  }

  Future<void> previous() async {
    if (state.canPrevious) await jumpTo(state.index);
  }

  /// Reject invalid page numbers without changing state or requesting data.
  Future<void> jumpTo(int page) async {
    if (_closed ||
        state.loading ||
        page < 1 ||
        (state.totalPages != null && page > state.totalPages!)) {
      return;
    }
    final index = page - 1;
    if (state.pages.containsKey(index)) {
      _refreshFailed = false;
      model.publish(
        ComicPaginationState(
          pages: state.pages,
          index: index,
          totalPages: state.totalPages,
          generation: state.generation,
        ),
      );
    } else {
      await _fetch(index);
    }
  }

  Future<void> refresh() => _fetch(0, refresh: true);

  Future<void> retry() async {
    if (state.error != null) {
      await _fetch(state.index, refresh: _refreshFailed);
    }
  }

  Future<void> _fetch(int index, {bool refresh = false}) async {
    if (_closed || state.loading) return;
    final old = state;
    final pages = Map<int, ComicPage>.of(old.pages)..remove(index);
    final loading = ComicPaginationState(
      pages: Map.unmodifiable(pages),
      index: index,
      totalPages: old.totalPages,
      loading: true,
      generation: old.generation,
    );
    _refreshFailed = false;
    model.publish(loading);
    bool current() => !_closed && identical(state, loading);
    try {
      final page = await _fetchPage(index + 1);
      if (!current()) return;
      // Empty and repeated content are real source results, not evidence of a
      // last page. Only an explicit total limits navigation.
      final total = page.totalPages ?? (refresh ? null : old.totalPages);
      model.publish(
        ComicPaginationState(
          pages: Map.unmodifiable({if (!refresh) ...pages, index: page}),
          index: index,
          totalPages: total,
          generation: old.generation + (refresh ? 1 : 0),
        ),
      );
    } catch (error) {
      if (!current()) return;
      _refreshFailed = refresh;
      model.publish(
        ComicPaginationState(
          pages: loading.pages,
          index: index,
          totalPages: old.totalPages,
          error: '$error',
          generation: old.generation,
        ),
      );
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    model.dispose();
  }
}
