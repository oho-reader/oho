import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/categories.dart';
import 'category_controller.dart';

class CategoryListState {
  const CategoryListState({
    this.pages = const [],
    this.index = 0,
    this.loading = false,
    this.error,
    this.failedIndex,
    this.refreshFailed = false,
    this.generation = 0,
  });
  final List<CategoryComicPage> pages;
  final int index;
  final bool loading;
  final String? error;
  final int? failedIndex;
  final bool refreshFailed;
  final int generation;
  CategoryComicPage? get current => pages.isEmpty ? null : pages[index];
  bool get canNext => !loading && current?.nextCursor != null;
}

final categoryListControllerProvider = NotifierProvider.autoDispose
    .family<CategoryListController, CategoryListState, CategoryEntry>(
      CategoryListController.new,
    );

class CategoryListController extends Notifier<CategoryListState> {
  CategoryListController(this.entry);
  final CategoryEntry entry;
  CategoryCatalog? _catalog;

  @override
  CategoryListState build() {
    _catalog = ref.watch(categoryCatalogProvider).value;
    if (_catalog != null) {
      scheduleMicrotask(() {
        if (ref.mounted) unawaited(_fetch(0));
      });
    }
    return const CategoryListState();
  }

  Future<void> next() async {
    if (!state.canNext) return;
    final index = state.index + 1;
    if (index < state.pages.length) {
      state = CategoryListState(
        pages: state.pages,
        index: index,
        generation: state.generation,
      );
    } else {
      await _fetch(index);
    }
  }

  void previous() {
    if (state.loading || state.index == 0) return;
    state = CategoryListState(
      pages: state.pages,
      index: state.index - 1,
      generation: state.generation,
    );
  }

  Future<void> refresh() => _fetch(0, refresh: true);
  Future<void> retry() async {
    if (state.failedIndex != null) {
      await _fetch(state.failedIndex!, refresh: state.refreshFailed);
    }
  }

  Future<void> _fetch(int index, {bool refresh = false}) async {
    final catalog = _catalog;
    final old = state;
    if (catalog == null || old.loading) return;
    final loading = CategoryListState(
      pages: old.pages,
      index: old.index,
      loading: true,
      generation: old.generation,
    );
    state = loading;
    bool current() => ref.mounted && identical(state, loading);
    try {
      final page = await catalog.getPage(
        entry,
        index == 0 ? null : old.pages[index - 1].nextCursor,
      );
      if (!current()) return;
      final previous = refresh
          ? <CategoryComicPage>[]
          : old.pages.take(index).toList();
      final seen = {
        for (final page in previous)
          for (final comic in page.items) comic.id,
      };
      if (previous.isNotEmpty &&
          page.items.every((comic) => seen.contains(comic.id))) {
        final last = previous.removeLast();
        previous.add(CategoryComicPage(items: last.items, totalPages: index));
        state = CategoryListState(
          pages: previous,
          index: old.index,
          generation: old.generation,
        );
        return;
      }
      final total = page.totalPages ?? previous.firstOrNull?.totalPages;
      final ended =
          page.items.isEmpty ||
          page.nextCursor == null ||
          (total != null && index + 1 >= total) ||
          previous.any((cached) => cached.nextCursor == page.nextCursor);
      state = CategoryListState(
        pages: [
          ...previous,
          CategoryComicPage(
            items: page.items,
            nextCursor: ended ? null : page.nextCursor,
            totalPages: ended ? index + 1 : total,
          ),
        ],
        index: index,
        generation: old.generation + (refresh ? 1 : 0),
      );
    } catch (error) {
      if (!current()) return;
      state = CategoryListState(
        pages: old.pages,
        index: old.index,
        error: '$error',
        failedIndex: index,
        refreshFailed: refresh,
        generation: old.generation,
      );
    }
  }
}
