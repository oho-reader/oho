import 'package:flutter/foundation.dart';

import '../../models/explore/explore.dart';
import '../source/catalog.dart';
import '../../models/comics/comics.dart';
import '../comics/pagination.dart';
export '../../models/explore/explore.dart';

class ExploreService implements Listenable {
  ExploreService(this._sources, this.model) {
    model.addListener(_syncCovers);
  }
  final SourceService _sources;

  /// Ownership of the injected model transfers to this service.
  final ExploreCatalogModel model;
  bool _disposed = false;
  final _covers = <(String, String, String), _CoverLoad>{};
  static const storageKey = ExploreCatalogModel.storageKey;
  List<SourceExplore> get entries => model.entries;
  List<SourceExplore> get _entries => model.entries;
  Future<void> get saved => model.saved;
  String? get error => model.error;
  Future<void> reorder(int oldIndex, int newIndex) =>
      model.reorder(oldIndex, newIndex);

  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);
  void _syncCovers() {
    final revisions = {
      for (final entry in entries) entry.sourceId: entry.revision,
    };
    _covers.removeWhere((key, _) => revisions[key.$1] != key.$2);
  }

  void _check(SourceExplore entry) {
    if (!_entries.any(
      (current) =>
          current.key == entry.key && current.revision == entry.revision,
    )) {
      throw const SourceException('notFound', '探索栏目已更改或不可用，请返回探索页');
    }
  }

  Future<ComicPage> getPage(
    SourceExplore entry,
    int page, {
    Map<String, Object?>? filters,
  }) async {
    _check(entry);
    final plugin = await _sources.load(entry.sourceId);
    final data = await plugin.call('getList', {
      'target': entry.target,
      'page': page,
      'filters': {...entry.filters, ...(filters ?? model.filtersFor(entry))},
    }) as Map;
    _check(entry);
    return ComicPage.fromJson(entry.sourceId, data);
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

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    model.removeListener(_syncCovers);
    _covers.clear();
    model.dispose();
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
