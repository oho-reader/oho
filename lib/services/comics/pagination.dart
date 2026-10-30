import 'package:flutter/foundation.dart';

import '../../models/comics/pagination.dart';
export '../../models/comics/pagination.dart';

/// Owns one transient comic list: cached pages, requests and failure recovery.
///
/// Replace and dispose the list when its query, source or revision changes.
/// Disposal invalidates outstanding results without cancelling source transport.
/// Callers retain ownership of visibility and when to start loading.
class ComicPaginationService implements Listenable {
  ComicPaginationService(
    this._fetchPage, {
    int generation = 0,
    ComicPaginationModel? model,
  }) : model = model ?? ComicPaginationModel(generation: generation);

  final ComicPaginationModel model;
  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);
  final Future<ComicPage> Function(String? cursor) _fetchPage;
  ComicPaginationState get _state => model.state;
  bool _closed = false;
  int? _failedIndex;
  bool _refreshFailed = false;

  ComicPaginationState get state => _state;

  Future<void> load() async {
    if (_state.pages.isEmpty) await _fetch(0);
  }

  Future<void> next() async {
    if (_closed || !_state.canNext) return;
    final index = _state.index + 1;
    if (index < _state.pages.length) {
      _show(index);
    } else {
      await _fetch(index);
    }
  }

  void previous() {
    if (_closed || _state.loading || _state.index == 0) return;
    _show(_state.index - 1);
  }

  Future<void> refresh() => _fetch(0, refresh: true);

  Future<void> retry() async {
    final index = _failedIndex;
    if (index != null) await _fetch(index, refresh: _refreshFailed);
  }

  void _show(int index) {
    _failedIndex = null;
    _refreshFailed = false;
    _publish(
      ComicPaginationState(
        pages: _state.pages,
        index: index,
        generation: _state.generation,
      ),
    );
  }

  void _publish(ComicPaginationState value) {
    model.publish(value);
  }

  Future<void> _fetch(int index, {bool refresh = false}) async {
    if (_closed || _state.loading) return;
    final old = _state;
    final loading = ComicPaginationState(
      pages: old.pages,
      index: old.index,
      loading: true,
      generation: old.generation,
    );
    _failedIndex = null;
    _refreshFailed = false;
    _publish(loading);
    bool current() => !_closed && identical(_state, loading);
    try {
      final page = await _fetchPage(
        index == 0 ? null : old.pages[index - 1].nextCursor,
      );
      if (!current()) return;
      final previous = refresh ? <ComicPage>[] : old.pages.take(index).toList();
      final seen = {
        for (final cached in previous)
          for (final comic in cached.items) comic.identity.key,
      };
      // Empty or entirely repeated extra pages terminate the existing list.
      // Partially repeated pages retain the source's original content and order.
      if (previous.isNotEmpty &&
          page.items.every((comic) => seen.contains(comic.identity.key))) {
        _publish(
          ComicPaginationState(
            pages: List.unmodifiable([
              for (var i = 0; i < previous.length; i++)
                ComicPage(
                  items: previous[i].items,
                  nextCursor: i == previous.length - 1
                      ? null
                      : previous[i].nextCursor,
                  totalPages: previous.length,
                ),
            ]),
            index: old.index,
            generation: old.generation,
          ),
        );
        return;
      }
      final total = page.totalPages ?? previous.firstOrNull?.totalPages;
      final ended =
          page.items.isEmpty ||
          page.nextCursor == null ||
          (total != null && index + 1 >= total) ||
          previous.any((cached) => cached.nextCursor == page.nextCursor);
      final normalizedTotal = ended ? index + 1 : total;
      _publish(
        ComicPaginationState(
          pages: List.unmodifiable([
            for (final cached in previous)
              ComicPage(
                items: cached.items,
                nextCursor: cached.nextCursor,
                totalPages: normalizedTotal,
              ),
            ComicPage(
              items: page.items,
              nextCursor: ended ? null : page.nextCursor,
              totalPages: normalizedTotal,
            ),
          ]),
          index: index,
          generation: old.generation + (refresh ? 1 : 0),
        ),
      );
    } catch (error) {
      if (!current()) return;
      _failedIndex = index;
      _refreshFailed = refresh;
      _publish(
        ComicPaginationState(
          pages: old.pages,
          index: old.index,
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
