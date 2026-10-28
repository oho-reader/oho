import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sources.dart';

/// Only list metadata, never a reason to fetch comic details.
class ComicSummary {
  ComicSummary.fromJson(this.sourceId, Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      coverUrl = data['coverUrl'] as String?,
      authors = [
        for (final tag in data['tags'] as List? ?? const [])
          if ((tag as Map)['kind'] == 'author') tag['name'] as String,
      ],
      tags = [
        for (final tag in data['tags'] as List? ?? const [])
          if ((tag as Map)['kind'] != 'author') tag['name'] as String,
      ];

  final String sourceId;
  final String id;
  final String title;
  final String? coverUrl;
  final List<String> authors;
  final List<String> tags;
}

class ExplorePageData {
  const ExplorePageData({
    required this.items,
    required this.nextCursor,
    this.totalPages,
  });

  ExplorePageData.fromJson(String sourceId, Map data)
    : items = [
        for (final item in data['items'] as List)
          ComicSummary.fromJson(sourceId, item as Map),
      ],
      nextCursor = data['nextCursor'] as String?,
      totalPages = data['totalPages'] as int?;

  final List<ComicSummary> items;
  final String? nextCursor;
  final int? totalPages;
}

/// Aggregates columns and persists their order independently of source settings.
/// Hidden/disabled columns retain their slots; new columns are appended.
class ExploreCatalog extends ChangeNotifier {
  ExploreCatalog._(this._sources, this._store, this._order);

  static const storageKey = 'explore.order';
  final SourceCatalog _sources;
  final SharedPreferencesAsync _store;
  final List<String> _order;
  List<SourceExplore> _entries = const [];
  final _covers = <(String, String, String), _CoverLoad>{};
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _error;

  List<SourceExplore> get entries => List.unmodifiable(_entries);
  String? get error => _error;
  Future<void> get saved => _pendingWrite;

  static Future<ExploreCatalog> load(
    SourceCatalog sources, [
    SharedPreferencesAsync? store,
  ]) async {
    store ??= SharedPreferencesAsync();
    final raw = await store.getStringList(storageKey) ?? [];
    final catalog = ExploreCatalog._(sources, store, raw.toSet().toList());
    catalog._sync();
    sources.addListener(catalog._sync);
    return catalog;
  }

  void _sync() {
    final available = _sources.explore;
    var added = false;
    for (final entry in available) {
      if (!_order.contains(entry.key)) {
        _order.add(entry.key);
        added = true;
      }
    }
    available.sort(
      (a, b) => _order.indexOf(a.key).compareTo(_order.indexOf(b.key)),
    );
    final changed =
        available.length != _entries.length ||
        List.generate(available.length, (i) => i).any(
          (i) =>
              available[i].key != _entries[i].key ||
              available[i].revision != _entries[i].revision,
        );
    _entries = available;
    final revisions = {
      for (final entry in available) entry.sourceId: entry.revision,
    };
    _covers.removeWhere((key, _) => revisions[key.$1] != key.$2);
    if (added) unawaited(_save());
    if (changed) notifyListeners();
  }

  Future<void> reorder(int oldIndex, int newIndex) {
    final visible = [..._entries];
    visible.insert(newIndex, visible.removeAt(oldIndex));
    final keys = _entries.map((entry) => entry.key).toSet();
    var index = 0;
    for (var i = 0; i < _order.length; i++) {
      if (keys.contains(_order[i])) _order[i] = visible[index++].key;
    }
    _entries = visible;
    notifyListeners();
    return _save();
  }

  Future<void> _save() {
    final snapshot = List<String>.of(_order);
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setStringList(storageKey, snapshot);
        if (!_disposed) {
          _error = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          _error = '未能保存 Explore 排序，重启后可能丢失';
          notifyListeners();
        }
      }
    });
  }

  Future<ExplorePageData> getPage(SourceExplore entry, String? cursor) async {
    final plugin = await _sources.load(entry.sourceId);
    final data = await plugin.call('getList', {
      'target': entry.target,
      'cursor': cursor,
      'filters': entry.filters,
    }) as Map;
    return ExplorePageData.fromJson(entry.sourceId, data);
  }

  (String, String, String) _coverKey(ComicSummary comic) => (
    comic.sourceId,
    _entries.where((entry) => entry.sourceId == comic.sourceId).first.revision,
    comic.coverUrl!,
  );

  Uint8List? cachedCover(ComicSummary comic) =>
      _covers[_coverKey(comic)]?.bytes;

  /// Retain both in-flight work and bytes beyond recycled list-item lifetimes.
  Future<Uint8List> readCover(ComicSummary comic) {
    final key = _coverKey(comic);
    return _covers.putIfAbsent(key, () {
      final cover = _CoverLoad(() async {
        final plugin = await _sources.load(comic.sourceId);
        return plugin.readCover(comic.coverUrl!);
      });
      cover.future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {
          if (identical(_covers[key], cover)) _covers.remove(key);
        },
      );
      return cover;
    }).future;
  }

  @override
  void dispose() {
    _disposed = true;
    _sources.removeListener(_sync);
    _covers.clear();
    super.dispose();
  }
}

class _CoverLoad {
  _CoverLoad(Future<Uint8List> Function() load) {
    future = load().then((value) {
      bytes = value;
      return value;
    });
  }

  late final Future<Uint8List> future;
  Uint8List? bytes;
}
