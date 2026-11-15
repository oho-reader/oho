import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/category_repository.dart';
import 'package:oho/domain/source.dart';

class CategoryState {
  const CategoryState({
    this.sources = const [],
    this.source,
    this.groups = const [],
    this.loading = false,
    this.error,
    this.preferenceError,
  });
  final List<CategorySource> sources;
  final CategorySource? source;
  final List<CategoryGroup> groups;
  final bool loading;
  final String? error;
  final String? preferenceError;
}

final categoryViewModelProvider =
    NotifierProvider<CategoryViewModel, CategoryState>(CategoryViewModel.new);

class CategoryViewModel extends Notifier<CategoryState> {
  CategoryRepository? _catalog;
  int _request = 0;
  bool _active = true;

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) {
      scheduleMicrotask(() {
        if (ref.mounted &&
            _active &&
            (state.error != null || state.groups.isEmpty)) {
          unawaited(refresh());
        }
      });
    }
  }

  @override
  CategoryState build() {
    ref.onCancel(() => setActive(false));
    ref.onResume(() => setActive(true));
    _request++;
    final catalog = ref
        .watch(categoryRepositoryProvider)
        .unwrapPrevious()
        .value;
    _catalog = catalog;
    if (catalog == null) return const CategoryState();
    void changed() {
      final selected = catalog.selected;
      if (selected?.id != state.source?.id ||
          selected?.revision != state.source?.revision) {
        _reset();
      } else {
        state = CategoryState(
          sources: catalog.entries,
          source: selected,
          groups: state.groups,
          loading: state.loading,
          error: state.error,
          preferenceError: catalog.error,
        );
      }
    }

    catalog.preferences.addListener(changed);
    ref.onDispose(() => catalog.preferences.removeListener(changed));
    scheduleMicrotask(() {
      if (ref.mounted) _reset();
    });
    return CategoryState(sources: catalog.entries, source: catalog.selected);
  }

  void select(String id) => _catalog?.select(id);

  void _reset() {
    _request++;
    state = CategoryState(
      sources: _catalog!.entries,
      source: _catalog!.selected,
      preferenceError: _catalog!.error,
    );
    if (_active) unawaited(refresh());
  }

  Future<void> refresh() async {
    final catalog = _catalog;
    final source = state.source;
    if (catalog == null || source == null || state.loading) return;
    final request = ++_request;
    state = CategoryState(
      sources: catalog.entries,
      source: source,
      groups: state.groups,
      loading: true,
      preferenceError: catalog.error,
    );
    try {
      final groups = await catalog.getCategories(source);
      if (!ref.mounted || request != _request) return;
      state = CategoryState(
        sources: catalog.entries,
        source: source,
        groups: groups,
        preferenceError: catalog.error,
      );
    } catch (error, stack) {
      if (!ref.mounted || request != _request) return;
      ref
          .read(appLogProvider)
          .failure(
            'categories',
            'Load categories failed',
            error,
            stack,
            sourceId: source.id,
            sourceName: source.name,
          );
      state = CategoryState(
        sources: catalog.entries,
        source: source,
        groups: state.groups,
        error: '$error',
        preferenceError: catalog.error,
      );
    }
  }
}
