import 'package:oho/app/providers.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/categories/categories.dart';
import '../../services/comics/pagination.dart';

final categoryListControllerProvider = NotifierProvider.autoDispose
    .family<CategoryListController, ComicPaginationState, CategoryEntry>(
      CategoryListController.new,
    );

class CategoryListController extends Notifier<ComicPaginationState> {
  CategoryListController(this.entry);
  final CategoryEntry entry;
  ComicPaginationService? _pagination;
  CategoryService? _catalog;
  Map<String, String> _filters = const {};
  String? _revision;

  void setFilters(Map<String, String> values) {
    final source = _catalog?.entries
        .where((source) => source.id == entry.source.id)
        .firstOrNull;
    if (source != null) _catalog!.model.setFilters(source, values);
  }

  @override
  ComicPaginationState build() {
    final catalog = ref.watch(categoryCatalogProvider).value;
    _catalog = catalog;
    if (catalog == null) return const ComicPaginationState();
    void changed() {
      final source = catalog.entries
          .where((source) => source.id == entry.source.id)
          .firstOrNull;
      if (source?.revision != _revision ||
          (source != null &&
              !mapEquals(catalog.model.filtersFor(source), _filters))) {
        state = _reset(catalog);
      }
    }

    catalog.model.addListener(changed);
    ref.onDispose(() {
      catalog.model.removeListener(changed);
      _pagination?.dispose();
      _pagination = null;
    });
    return _reset(catalog);
  }

  ComicPaginationState _reset(CategoryService catalog) {
    _pagination?.dispose();
    _pagination = null;
    final source = catalog.entries
        .where((source) => source.id == entry.source.id)
        .firstOrNull;
    _revision = source?.revision;
    if (source == null) return const ComicPaginationState(error: '漫画源已不可用');
    final current = CategoryEntry(source, entry.title, entry.target);
    final filters = catalog.model.filtersFor(source);
    _filters = filters;
    final pagination = ComicPaginationService(
      (page) => catalog.getPage(current, page, filters: filters),
    );
    _pagination = pagination;
    pagination.addListener(() => state = pagination.state);
    scheduleMicrotask(() {
      if (ref.mounted && identical(_pagination, pagination)) {
        unawaited(pagination.load());
      }
    });
    return pagination.state;
  }

  Future<void> next() async => await _pagination?.next();
  Future<void> previous() async => await _pagination?.previous();
  Future<void> jumpTo(int page) async => await _pagination?.jumpTo(page);
  Future<void> refresh() async => await _pagination?.refresh();
  Future<void> retry() async => await _pagination?.retry();
}
