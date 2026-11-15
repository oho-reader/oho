import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/category_repository.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

class CategoryListState {
  const CategoryListState({
    this.pagination = const ComicPaginationState(loading: true),
    this.groups = const [],
    this.filters = const {},
  });
  final ComicPaginationState pagination;
  final List<SearchFilter> groups;
  final Map<String, Object?> filters;
}

final categoryListViewModelProvider = NotifierProvider.autoDispose
    .family<CategoryListViewModel, CategoryListState, CategoryEntry>(
      CategoryListViewModel.new,
    );

/// One target, one declaration/selection snapshot across all its pages.
class CategoryListViewModel extends Notifier<CategoryListState> {
  CategoryListViewModel(this.entry);
  final CategoryEntry entry;
  CategoryRepository? _catalog;
  ComicPaginationViewModel? _pagination;
  int _request = 0;
  String? _revision;

  @override
  CategoryListState build() {
    final catalog = ref
        .watch(categoryRepositoryProvider)
        .unwrapPrevious()
        .value;
    _catalog = catalog;
    ref.onDispose(() {
      _request++;
      _pagination?.dispose();
    });
    if (catalog != null) {
      void changed() {
        final source = catalog.entries
            .where((s) => s.id == entry.source.id)
            .firstOrNull;
        if (source?.revision != _revision) {
          unawaited(refresh());
        } else if (source != null && _pagination != null) {
          final filters = catalog.preferences.filtersFor(
            source,
            target: entry.target,
            groups: state.groups,
          );
          if (jsonEncode(filters) != jsonEncode(state.filters)) {
            _start(
              CategoryEntry(source, entry.title, entry.target),
              state.groups,
              filters,
            );
          }
        }
      }

      catalog.preferences.addListener(changed);
      ref.onDispose(() => catalog.preferences.removeListener(changed));
      scheduleMicrotask(() {
        if (ref.mounted) unawaited(_prepare());
      });
    }
    return const CategoryListState();
  }

  Future<void> refresh() => _prepare(forceRefresh: true);

  Future<void> _prepare({bool forceRefresh = false}) async {
    final catalog = _catalog;
    if (catalog == null) return;
    final request = ++_request;
    _pagination?.dispose();
    _pagination = null;
    final source = catalog.entries
        .where((s) => s.id == entry.source.id)
        .firstOrNull;
    _revision = source?.revision;
    state = const CategoryListState();
    if (source == null) {
      state = const CategoryListState(
        pagination: ComicPaginationState(error: '漫画源已不可用'),
      );
      return;
    }
    final current = CategoryEntry(source, entry.title, entry.target);
    try {
      final groups = await catalog.getFilters(current);
      if (!ref.mounted || request != _request) return;
      final filters = catalog.preferences.filtersFor(
        source,
        target: entry.target,
        groups: groups,
      );
      _start(current, groups, filters, forceRefresh: forceRefresh);
    } catch (error, stack) {
      if (ref.mounted && request == _request) {
        ref
            .read(appLogProvider)
            .failure(
              'categories',
              'Load category filters failed',
              error,
              stack,
              sourceId: source.id,
              sourceName: source.name,
            );
        state = CategoryListState(
          pagination: ComicPaginationState(error: '加载筛选失败：$error'),
        );
      }
    }
  }

  void _start(
    CategoryEntry current,
    List<SearchFilter> groups,
    Map<String, Object?> filters, {
    bool forceRefresh = false,
  }) {
    _pagination?.dispose();
    final pagination = ComicPaginationViewModel(
      (page) => _catalog!.getPage(
        current,
        page,
        filters: filters,
        filterGroups: groups,
      ),
      onError: (error, stack) => ref
          .read(appLogProvider)
          .failure(
            'categories',
            'Load category list failed',
            error,
            stack,
            sourceId: current.source.id,
            sourceName: current.source.name,
          ),
      cursorCache: _catalog!.listCache(current, filters),
      fetchSeek: current.source.pagination == 'cursor'
          ? (seek) => _catalog!.getPage(
              current,
              1,
              seek: seek,
              filters: filters,
              filterGroups: groups,
            )
          : null,
      fetchCursor: current.source.pagination == 'cursor'
          ? (cursor) => _catalog!.getPage(
              current,
              1,
              cursor: cursor,
              filters: filters,
              filterGroups: groups,
            )
          : null,
      generation: state.pagination.generation + 1,
    );
    _pagination = pagination;
    void publish() {
      if (ref.mounted && identical(_pagination, pagination)) {
        state = CategoryListState(
          pagination: pagination.state,
          groups: groups,
          filters: filters,
        );
      }
    }

    pagination.addListener(publish);
    publish();
    unawaited(forceRefresh ? pagination.refresh() : pagination.load());
  }

  void setFilters(Map<String, Object?> values) {
    if (state.pagination.loading || _catalog == null) return;
    final source = _catalog!.entries
        .where((s) => s.id == entry.source.id)
        .firstOrNull;
    if (source == null) return;
    final groups = state.groups;
    _catalog!.preferences.setFilters(
      source,
      values,
      target: entry.target,
      groups: groups,
    );
    final filters = _catalog!.preferences.filtersFor(
      source,
      target: entry.target,
      groups: groups,
    );
    if (jsonEncode(filters) != jsonEncode(state.filters)) {
      _start(CategoryEntry(source, entry.title, entry.target), groups, filters);
    }
  }

  Future<void> next() async => await _pagination?.next();
  Future<void> previous() async => await _pagination?.previous();
  Future<void> jumpTo(int page) async => await _pagination?.jumpTo(page);
  Future<void> seek(ComicSeekRequest request) async =>
      await _pagination?.seek(request);
  Future<void> retry() async {
    if (_pagination == null) {
      await refresh();
    } else {
      await _pagination!.retry();
    }
  }
}
