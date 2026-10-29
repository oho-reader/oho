import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'comic_pagination.dart';
import 'comics.dart';
import 'sources.dart';

class CategoryEntry {
  CategoryEntry(this.source, this.title, Map target)
    : target = Map<String, Object?>.unmodifiable(target);
  final CategorySource source;
  final String title;
  final Map<String, Object?> target;
}

class CategoryGroup {
  const CategoryGroup(this.title, this.items);
  final String title;
  final List<CategoryEntry> items;
}

/// Source discovery, selection persistence and source calls for Category.
class CategoryCatalog extends ChangeNotifier {
  CategoryCatalog._(this._sources, this._store, this._selectedId, this._order);
  static const storageKey = 'category.source';
  static const orderStorageKey = 'category.order';
  final SourceCatalog _sources;
  final SharedPreferencesAsync _store;
  String? _selectedId;
  final List<String> _order;
  List<CategorySource> _entries = const [];
  Future<void> _saved = Future.value();
  bool _disposed = false;
  String? error;
  final _covers = <(String, String, String), Future<Uint8List>>{};

  List<CategorySource> get entries => List.unmodifiable(_entries);
  CategorySource? get selected =>
      _entries.where((entry) => entry.id == _selectedId).firstOrNull;
  Future<void> get saved => _saved;

  static Future<CategoryCatalog> load(
    SourceCatalog sources, [
    SharedPreferencesAsync? store,
  ]) async {
    store ??= SharedPreferencesAsync();
    final catalog = CategoryCatalog._(
      sources,
      store,
      await store.getString(storageKey),
      (await store.getStringList(orderStorageKey) ?? []).toSet().toList(),
    );
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  void _sync() {
    final entries = _sources.categorySources;
    var added = false;
    for (final entry in entries) {
      if (!_order.contains(entry.id)) {
        _order.add(entry.id);
        added = true;
      }
    }
    entries.sort(
      (a, b) => _order.indexOf(a.id).compareTo(_order.indexOf(b.id)),
    );
    final changed =
        entries.length != _entries.length ||
        List.generate(entries.length, (i) => i).any(
          (i) =>
              entries[i].id != _entries[i].id ||
              entries[i].revision != _entries[i].revision,
        );
    _entries = entries;
    if (selected == null) _selectedId = entries.firstOrNull?.id;
    final revisions = {for (final entry in entries) entry.id: entry.revision};
    _covers.removeWhere((key, _) => revisions[key.$1] != key.$2);
    if (added) unawaited(_saveOrder());
    if (changed) notifyListeners();
  }

  void select(String id) {
    if (id == _selectedId || !_entries.any((entry) => entry.id == id)) return;
    _selectedId = id;
    notifyListeners();
    _saved = _saved.then((_) async {
      try {
        await _store.setString(storageKey, id);
        if (!_disposed && error != null) {
          error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          error = '未能保存分类漫画源选择';
          notifyListeners();
        }
      }
    });
  }

  Future<void> reorder(int oldIndex, int newIndex) {
    final visible = [..._entries];
    visible.insert(newIndex, visible.removeAt(oldIndex));
    final ids = _entries.map((entry) => entry.id).toSet();
    var index = 0;
    for (var i = 0; i < _order.length; i++) {
      if (ids.contains(_order[i])) _order[i] = visible[index++].id;
    }
    _entries = visible;
    notifyListeners();
    return _saveOrder();
  }

  Future<void> _saveOrder() {
    final snapshot = List<String>.of(_order);
    final selectedId = _selectedId;
    return _saved = _saved.then((_) async {
      try {
        await _store.setStringList(orderStorageKey, snapshot);
        if (selectedId != null) await _store.setString(storageKey, selectedId);
        if (!_disposed) {
          error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          error = '未能保存分类排序，重启后可能丢失';
          notifyListeners();
        }
      }
    });
  }

  void _check(CategorySource source) {
    if (!_entries.any(
      (entry) => entry.id == source.id && entry.revision == source.revision,
    )) {
      throw const SourceException('notFound', '漫画源已更改或不可用，请返回分类页');
    }
  }

  Future<List<CategoryGroup>> getCategories(CategorySource source) async {
    _check(source);
    final plugin = await _sources.load(source.id);
    if (!plugin.supports('getCategories')) return const [];
    final data = await plugin.call('getCategories') as List;
    _check(source);
    return [
      for (final group in data.cast<Map>())
        CategoryGroup(group['title'] as String, [
          for (final item in (group['items'] as List).cast<Map>())
            CategoryEntry(
              source,
              item['title'] as String,
              item['target'] as Map,
            ),
        ]),
    ];
  }

  Future<ComicPage> getPage(CategoryEntry entry, String? cursor) async {
    _check(entry.source);
    final plugin = await _sources.load(entry.source.id);
    final data = await plugin.call('getList', {
      'target': entry.target,
      'cursor': cursor,
      'filters': <String, Object?>{},
    }) as Map;
    _check(entry.source);
    return ComicPage.fromJson(entry.source.id, data);
  }

  Future<Uint8List> readCover(CategoryEntry entry, ComicSummary comic) {
    _check(entry.source);
    final key = (entry.source.id, entry.source.revision, comic.coverUrl!);
    return _covers.putIfAbsent(key, () {
      final future = () async {
        final plugin = await _sources.load(entry.source.id);
        return plugin.readCover(comic.coverUrl!);
      }();
      future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_covers[key], future)) _covers.remove(key);
        },
      );
      return future;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _sources.removeListener(_sync);
    _covers.clear();
    super.dispose();
  }
}
