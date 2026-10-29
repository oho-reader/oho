import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comic_pagination.dart';
import '../../models/explore.dart';
import '../../models/sources.dart';

final exploreCatalogProvider = FutureProvider<ExploreCatalog?>((ref) async {
  final sources = ref.watch(sourceCatalogProvider);
  if (sources == null) return null;
  final catalog = await ExploreCatalog.load(sources);
  if (!ref.mounted) {
    catalog.dispose();
    return null;
  }
  ref.onDispose(catalog.dispose);
  return catalog;
});

/// Retained across shell navigation, without persisting fetched pages to disk.
final exploreControllerProvider =
    NotifierProvider<ExploreController, ExploreViewState>(
      ExploreController.new,
    );

class ExploreViewState {
  const ExploreViewState({
    this.entries = const [],
    this.selectedKey,
    this.tabs = const {},
  });

  final List<SourceExplore> entries;
  final String? selectedKey;
  final Map<String, ComicPaginationState> tabs;
  ComicPaginationState? get selected => tabs[selectedKey];
}

class ExploreController extends Notifier<ExploreViewState> {
  ExploreCatalog? _catalog;
  final _pagination = <String, ComicPagination>{};
  bool _active = true;

  /// Catalog changes may arrive after this page was removed or covered.
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) _scheduleLoad();
  }

  void _scheduleLoad() {
    scheduleMicrotask(() {
      if (!ref.mounted || !_active) return;
      final key = state.selectedKey;
      if (key == null) return;
      final tab = state.tabs[key];
      if (tab == null) {
        select(key);
      } else if (tab.error != null && !tab.loading) {
        unawaited(retry());
      }
    });
  }

  @override
  ExploreViewState build() {
    ref.onCancel(() => setActive(false));
    ref.onResume(() => setActive(true));
    ref.onDispose(() {
      for (final pagination in _pagination.values) {
        pagination.dispose();
      }
      _pagination.clear();
    });
    final catalog = ref.watch(exploreCatalogProvider).value;
    _catalog = catalog;
    if (catalog == null) return const ExploreViewState();
    void changed() => _reconcile();
    catalog.addListener(changed);
    ref.onDispose(() => catalog.removeListener(changed));
    final entries = catalog.entries;
    final selected = entries.firstOrNull?.key;
    if (selected != null) _scheduleLoad();
    return ExploreViewState(entries: entries, selectedKey: selected);
  }

  void _reconcile() {
    final entries = _catalog!.entries;
    final previous = {for (final entry in state.entries) entry.key: entry};
    final retained = {
      for (final entry in entries)
        if (previous[entry.key]?.revision == entry.revision) entry.key,
    };
    for (final key in _pagination.keys.toList()) {
      if (!retained.contains(key)) _pagination.remove(key)!.dispose();
    }
    final selected = entries.any((entry) => entry.key == state.selectedKey)
        ? state.selectedKey
        : entries.firstOrNull?.key;
    state = ExploreViewState(
      entries: entries,
      selectedKey: selected,
      tabs: {
        for (final entry in _pagination.entries) entry.key: entry.value.state,
      },
    );
    if (_active && selected != null && !_pagination.containsKey(selected)) {
      _scheduleLoad();
    }
  }

  void select(String key) {
    if (!state.entries.any((entry) => entry.key == key)) return;
    state = ExploreViewState(
      entries: state.entries,
      selectedKey: key,
      tabs: state.tabs,
    );
    if (!_active || _pagination.containsKey(key)) return;
    final entry = state.entries.firstWhere((entry) => entry.key == key);
    final catalog = _catalog!;
    final pagination = ComicPagination(
      (cursor) => catalog.getPage(entry, cursor),
    );
    _pagination[key] = pagination;
    pagination.addListener(() {
      state = ExploreViewState(
        entries: state.entries,
        selectedKey: state.selectedKey,
        tabs: {...state.tabs, key: pagination.state},
      );
    });
    unawaited(pagination.load());
  }

  ComicPagination? get _selected => _pagination[state.selectedKey];

  Future<void> next() async => await _selected?.next();
  void previous() => _selected?.previous();
  Future<void> refresh() async => await _selected?.refresh();
  Future<void> retry() async => await _selected?.retry();
}
