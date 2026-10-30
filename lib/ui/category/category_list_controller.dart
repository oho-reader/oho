import 'package:oho/app/providers.dart';

import 'dart:async';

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

  @override
  ComicPaginationState build() {
    final catalog = ref.watch(categoryCatalogProvider).value;
    _pagination = null;
    if (catalog == null) return const ComicPaginationState();
    final pagination = ComicPaginationService(
      (cursor) => catalog.getPage(entry, cursor),
    );
    _pagination = pagination;
    pagination.addListener(() => state = pagination.state);
    ref.onDispose(pagination.dispose);
    scheduleMicrotask(() {
      if (ref.mounted && identical(_pagination, pagination)) {
        unawaited(pagination.load());
      }
    });
    return pagination.state;
  }

  Future<void> next() async => await _pagination?.next();
  void previous() => _pagination?.previous();
  Future<void> refresh() async => await _pagination?.refresh();
  Future<void> retry() async => await _pagination?.retry();
}
