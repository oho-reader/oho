import 'package:flutter/foundation.dart';

import 'comics.dart';

/// A source-provided comic list page, addressed by a one-based page number.
class ComicPage {
  ComicPage({required Iterable<ComicSummary> items, this.totalPages})
    : items = List.unmodifiable(items);

  factory ComicPage.fromJson(String sourceId, Map data) => ComicPage(
    items: [
      for (final item in data['items'] as List)
        ComicSummary.fromJson(sourceId, item as Map),
    ],
    totalPages: data['totalPages'] as int?,
  );

  final List<ComicSummary> items;
  final int? totalPages;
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
  });

  final Map<int, ComicPage> pages;
  final int index;
  final int? totalPages;
  final bool loading;
  final String? error;
  final int generation;
  ComicPage? get current => pages[index];
  bool get canPrevious => !loading && index > 0;
  bool get canNext =>
      !loading &&
      (current != null || error != null) &&
      (totalPages == null || index + 1 < totalPages!);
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
