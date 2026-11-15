import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/domain/pagination.dart';

/// Owns one transient comic list: sparse cached pages and direct page requests.
/// Replace and dispose the list when its query, source or revision changes.
/// Disposal invalidates outstanding results without cancelling source transport.
class ComicPaginationViewModel extends ChangeNotifier {
  ComicPaginationViewModel(
    this._fetchPage, {
    int generation = 0,
    this.fetchCursor,
    this.fetchSeek,
    ComicCursorCache? cursorCache,
    this.retainOnRefresh = false,
    this.onError,
  }) : _cursorCache = cursorCache ?? ComicCursorCache(),
       _state = ComicPaginationState(generation: generation) {
    if (fetchCursor != null) {
      _publish(
        ComicPaginationState(generation: generation, pagination: 'cursor'),
      );
    }
  }

  ComicPaginationState _state;
  void _publish(ComicPaginationState value) {
    _state = value;
    notifyListeners();
  }

  final bool retainOnRefresh;
  final void Function(Object error, StackTrace stack)? onError;
  final Future<ComicPage> Function(int page) _fetchPage;
  final Future<ComicPage> Function(String? cursor)? fetchCursor;
  final Future<ComicPage> Function(ComicSeekRequest request)? fetchSeek;
  final ComicCursorCache _cursorCache;
  Future<void> Function()? _retryPosition;
  final _cursors = <int, String?>{0: null};
  bool _closed = false;
  bool _refreshFailed = false;

  ComicPaginationState get state => _state;

  Future<void> load() async {
    if (state.pages.isEmpty && state.error == null) {
      final refresh = _cursorCache.refreshHead;
      _cursorCache.refreshHead = false;
      await _fetch(0, refresh: refresh);
    }
  }

  Future<void> next() async {
    if (state.canNext) await jumpTo(state.index + 2);
  }

  Future<void> previous() async {
    if (!state.canPrevious) return;
    if (state.isCursor && state.index == 0) {
      final cursor = state.current!.prevCursor!;
      await _position(['cursor', cursor], () => fetchCursor!(cursor));
    } else {
      await jumpTo(state.index);
    }
  }

  /// Reject invalid page numbers without changing state or requesting data.
  Future<void> jumpTo(int page) async {
    if (_closed ||
        state.loading ||
        page < 1 ||
        (state.singlePage && page != 1) ||
        (state.totalPages != null && page > state.totalPages!)) {
      return;
    }
    final index = page - 1;
    if (state.isCursor &&
        !state.pages.containsKey(index) &&
        !(index == state.index + 1 && state.current?.nextCursor != null)) {
      return;
    }
    if (state.pages.containsKey(index)) {
      _refreshFailed = false;
      _retryPosition = null;
      _publish(
        ComicPaginationState(
          pages: state.pages,
          pagination: state.pagination,
          singlePage: state.singlePage,
          index: index,
          totalPages: state.totalPages,
          generation: state.generation,
        ),
      );
    } else {
      await _fetch(index);
    }
  }

  Future<void> seek(ComicSeekRequest request) async {
    if (_closed ||
        state.loading ||
        fetchSeek == null ||
        state.current?.position != request.anchor ||
        state.current?.seek?.allows(request) != true) {
      return;
    }
    await _position(['seek', request.toJson()], () => fetchSeek!(request));
  }

  /// Positioning replaces navigation, never session storage. Failure keeps the
  /// old page visible and retry replays the exact failed positioning request.
  Future<void> _position(Object key, Future<ComicPage> Function() fetch) async {
    if (_closed || state.loading) return;
    final old = state;
    final loading = ComicPaginationState(
      pages: old.pages,
      index: old.index,
      pagination: old.pagination,
      totalPages: old.totalPages,
      generation: old.generation,
      loading: true,
    );
    _publish(loading);
    try {
      final requestKey = jsonEncode(key);
      final page = _cursorCache.requests[requestKey] ?? await fetch();
      if (_closed || !identical(state, loading)) return;
      if (page.pagination != 'cursor' || page.singlePage) {
        throw StateError('Positioning requires a cursor list');
      }
      _remember(requestKey, page);
      _cursors
        ..clear()
        ..[0] = null;
      _retryPosition = null;
      _refreshFailed = false;
      _publish(
        ComicPaginationState(
          pages: {0: page},
          pagination: 'cursor',
          generation: old.generation + 1,
        ),
      );
    } catch (error, stack) {
      if (_closed || !identical(state, loading)) return;
      onError?.call(error, stack);
      _retryPosition = () => _position(key, fetch);
      _publish(
        ComicPaginationState(
          pages: old.pages,
          index: old.index,
          pagination: old.pagination,
          totalPages: old.totalPages,
          generation: old.generation,
          error: '$error',
        ),
      );
    }
  }

  void _remember(String requestKey, ComicPage page) {
    _cursorCache.requests[requestKey] = page;
    if (page.position != null) _cursorCache.positions[page.position!] = page;
  }

  Future<void> refresh() {
    _retryPosition = null;
    return _fetch(0, refresh: true);
  }

  Future<void> retry() async {
    if (_retryPosition != null && state.error != null) {
      await _retryPosition!();
      return;
    }
    if (state.error != null) {
      await _fetch(_refreshFailed ? 0 : state.index, refresh: _refreshFailed);
    }
  }

  Future<void> _fetch(int index, {bool refresh = false}) async {
    if (_closed || state.loading) return;
    final old = state;
    final cursor = refresh || index == 0
        ? null
        : _cursors[index] ?? old.pages[index - 1]?.nextCursor;
    if (old.isCursor && index > 0 && cursor == null) return;
    final pages = Map<int, ComicPage>.of(old.pages);
    if (!refresh || !retainOnRefresh) pages.remove(index);
    final loading = ComicPaginationState(
      pages: Map.unmodifiable(pages),
      pagination: old.pagination,
      singlePage: old.singlePage,
      index: refresh && retainOnRefresh ? old.index : index,
      totalPages: old.totalPages,
      loading: true,
      generation: old.generation,
    );
    _refreshFailed = false;
    _publish(loading);
    bool current() => !_closed && identical(state, loading);
    try {
      final requestKey = jsonEncode(['cursor', cursor]);
      final page = fetchCursor == null
          ? await _fetchPage(index + 1)
          : (!refresh ? _cursorCache.requests[requestKey] : null) ??
                (!refresh && cursor != null
                    ? _cursorCache.positions[cursor]
                    : null) ??
                await fetchCursor!(cursor);
      if (!current()) return;
      if (page.pagination != old.pagination) {
        throw StateError('Pagination mode mismatch');
      }
      if (page.singlePage &&
          (index != 0 ||
              (page.totalPages != null && page.totalPages != 1) ||
              page.nextCursor != null)) {
        throw StateError('Single-page list has conflicting pagination');
      }
      if (old.isCursor &&
          page.nextCursor != null &&
          (page.nextCursor == cursor ||
              (!refresh &&
                  _cursors.entries.any(
                    (e) => e.key <= index && e.value == page.nextCursor,
                  )))) {
        throw StateError('Repeated cursor');
      }
      if (old.isCursor) _remember(requestKey, page);
      _retryPosition = null;
      if (refresh) _cursors.clear();
      _cursors[index] = cursor;
      if (page.nextCursor != null) _cursors[index + 1] = page.nextCursor;
      // Empty and repeated content are real source results, not evidence of a
      // last page. Only an explicit declaration limits navigation.
      final total = page.singlePage
          ? 1
          : old.isCursor
          ? null
          : page.totalPages ?? (refresh ? null : old.totalPages);
      _publish(
        ComicPaginationState(
          pages: Map.unmodifiable({if (!refresh) ...pages, index: page}),
          pagination: old.pagination,
          singlePage: page.singlePage,
          index: index,
          totalPages: total,
          generation: old.generation + (refresh ? 1 : 0),
        ),
      );
    } catch (error, stack) {
      if (!current()) return;
      onError?.call(error, stack);
      _refreshFailed = refresh;
      _publish(
        ComicPaginationState(
          pages: refresh
              ? (retainOnRefresh ? old.pages : const {})
              : loading.pages,
          pagination: old.pagination,
          singlePage: old.singlePage,
          index: refresh && retainOnRefresh ? old.index : index,
          totalPages: old.totalPages,
          error: '$error',
          generation: old.generation,
        ),
      );
    }
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    super.dispose();
  }
}

/// Sparse cached pages keyed by zero-based index, including the requested index
/// when loading or showing an error. Missing pages are never fetched implicitly.
class ComicPaginationState {
  const ComicPaginationState({
    this.pages = const {},
    this.index = 0,
    this.totalPages,
    this.loading = false,
    this.error,
    this.generation = 0,
    this.pagination = 'page',
    this.singlePage = false,
  });

  final Map<int, ComicPage> pages;
  final int index;
  final int? totalPages;
  final bool loading;
  final String? error;
  final int generation;
  final String pagination;
  final bool singlePage;
  bool get isCursor => pagination == 'cursor';
  ComicPage? get current => pages[index];
  bool get canPrevious =>
      !singlePage &&
      !loading &&
      (index > 0 || (isCursor && current?.prevCursor != null));
  bool get canNext =>
      !singlePage &&
      !loading &&
      (isCursor
          ? current != null && current!.nextCursor != null
          : (current != null || error != null) &&
                (totalPages == null || index + 1 < totalPages!));
}
