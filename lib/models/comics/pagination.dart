import 'package:flutter/foundation.dart';

import 'comics.dart';

/// A source-provided comic list page, before or after pagination normalization.
class ComicPage {
  ComicPage({
    required Iterable<ComicSummary> items,
    this.nextCursor,
    this.totalPages,
  }) : items = List.unmodifiable(items);

  factory ComicPage.fromJson(String sourceId, Map data) => ComicPage(
    items: [
      for (final item in data['items'] as List)
        ComicSummary.fromJson(sourceId, item as Map),
    ],
    nextCursor: data['nextCursor'] as String?,
    totalPages: data['totalPages'] as int?,
  );

  final List<ComicSummary> items;
  final String? nextCursor;
  final int? totalPages;
}

/// An immutable view of a list's pagination, shared by callers and tests.
class ComicPaginationState {
  const ComicPaginationState({
    this.pages = const [],
    this.index = 0,
    this.loading = false,
    this.error,
    this.generation = 0,
  });

  final List<ComicPage> pages;
  final int index;
  final bool loading;
  final String? error;
  final int generation;
  ComicPage? get current => pages.isEmpty ? null : pages[index];
  bool get canNext => !loading && current?.nextCursor != null;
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
