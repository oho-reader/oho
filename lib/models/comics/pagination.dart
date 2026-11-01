import 'package:flutter/foundation.dart';

import 'comics.dart';

/// A source-provided comic list page with an explicit addressing mode.
class ComicPage {
  ComicPage({
    required Iterable<ComicSummary> items,
    this.totalPages,
    this.nextCursor,
    this.pagination = 'page',
  }) : items = List.unmodifiable(items);

  factory ComicPage.fromJson(
    String sourceId,
    Map data, {
    String pagination = 'page',
  }) => ComicPage(
    items: [
      for (final item in data['items'] as List)
        ComicSummary.fromJson(sourceId, item as Map),
    ],
    totalPages: pagination == 'page' ? data['totalPages'] as int? : null,
    nextCursor: pagination == 'cursor' ? data['nextCursor'] as String? : null,
    pagination: pagination,
  );

  final List<ComicSummary> items;
  final int? totalPages;
  final String? nextCursor;
  final String pagination;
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
  });

  final Map<int, ComicPage> pages;
  final int index;
  final int? totalPages;
  final bool loading;
  final String? error;
  final int generation;
  final String pagination;
  bool get isCursor => pagination == 'cursor';
  ComicPage? get current => pages[index];
  bool get canPrevious => !loading && index > 0;
  bool get canNext =>
      !loading &&
      (isCursor
          ? current != null && current!.nextCursor != null
          : (current != null || error != null) &&
                (totalPages == null || index + 1 < totalPages!));
}

/// The sole published state for one transient comic list.
class ComicPaginationModel extends ChangeNotifier {
  ComicPaginationModel({int generation = 0})
    : _state = ComicPaginationState(generation: generation);
  ComicPaginationState _state;
  ComicPaginationState get state => _state;
  void publish(ComicPaginationState value) {
    _state = value;
    notifyListeners();
  }
}
