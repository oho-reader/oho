import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';

import '../../app/providers.dart';
import '../../services/comics/pagination.dart';
import '../../services/explore/explore.dart';
import '../../models/sources/sources.dart';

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
  ExploreService? _catalog;
  final _pagination = <String, ComicPaginationService>{};
  final _filters = <String, Map<String, String>>{};

  Map<String, String> get filters {
    final entry = state.entries
        .where((entry) => entry.key == state.selectedKey)
        .firstOrNull;
    return entry == null ? const {} : _catalog!.model.filtersFor(entry);
  }

  void setFilters(Map<String, String> values) {
    final entry = state.entries
        .where((entry) => entry.key == state.selectedKey)
        .firstOrNull;
    if (entry != null) _catalog!.model.setFilters(entry, values);
  }

  bool _active = true;
  ComicPaginationState? _inactiveSelection;
  String? _selectedKey;

  /// Catalog changes may arrive after this page was removed or covered.
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) {
      _scheduleLoad(retryState: _inactiveSelection);
    } else {
      _inactiveSelection = _selected?.state;
    }
  }

  void _scheduleLoad({ComicPaginationState? retryState}) {
    scheduleMicrotask(() {
      if (!ref.mounted || !_active) return;
      final key = state.selectedKey;
      if (key == null) return;
      final tab = state.tabs[key];
      if (tab == null) {
        select(key);
      } else if (identical(tab, retryState) &&
          tab.error != null &&
          !tab.loading) {
        // Only retry the error that was visible before leaving. Closing a jump
        // dialog must not retry a newly failed target request a second time.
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
      _filters.clear();
    });
    final catalog = ref.watch(exploreCatalogProvider).value;
    _catalog = catalog;
    if (catalog == null) {
      _selectedKey = null;
      return const ExploreViewState();
    }
    void changed() => _reconcile();
    catalog.model.addListener(changed);
    ref.onDispose(() => catalog.model.removeListener(changed));
    final entries = catalog.entries;
    final selected = entries.firstOrNull?.key;
    _selectedKey = selected;
    if (selected != null) _scheduleLoad();
    return ExploreViewState(entries: entries, selectedKey: selected);
  }

  void _reconcile() {
    final entries = _catalog!.entries;
    final previous = {for (final entry in state.entries) entry.key: entry};
    final retained = {
      for (final entry in entries)
        if (previous[entry.key]?.revision == entry.revision &&
            (!_pagination.containsKey(entry.key) ||
                mapEquals(
                  _filters[entry.key],
                  _catalog!.model.filtersFor(entry),
                )))
          entry.key,
    };
    for (final key in _pagination.keys.toList()) {
      if (!retained.contains(key)) {
        _pagination.remove(key)!.dispose();
        _filters.remove(key);
      }
    }
    final selected = entries.any((entry) => entry.key == state.selectedKey)
        ? state.selectedKey
        : entries.firstOrNull?.key;
    _selectedKey = selected;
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
    _selectedKey = key;
    state = ExploreViewState(
      entries: state.entries,
      selectedKey: key,
      tabs: state.tabs,
    );
    if (!_active || _pagination.containsKey(key)) return;
    final entry = state.entries.firstWhere((entry) => entry.key == key);
    final catalog = _catalog!;
    final filters = catalog.model.filtersFor(entry);
    _filters[key] = filters;
    final pagination = ComicPaginationService(
      (page) => catalog.getPage(entry, page, filters: filters),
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

  ComicPaginationService? get _selected => _pagination[_selectedKey];

  Future<void> next() async => await _selected?.next();
  Future<void> previous() async => await _selected?.previous();
  Future<void> jumpTo(int page) async => await _selected?.jumpTo(page);
  Future<void> refresh() async => await _selected?.refresh();
  Future<void> retry() async => await _selected?.retry();
}
