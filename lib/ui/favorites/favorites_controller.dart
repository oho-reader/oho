import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/favorites/view_settings.dart';
import '../../models/sources/sources.dart';
import '../../services/favorites/network_favorites.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../services/comics/pagination.dart';
import '../../models/favorites/favorites.dart';

final favoritesSnapshotProvider = StreamProvider.autoDispose<FavoritesSnapshot>(
  (ref) {
    return ref.watch(favoritesProvider)?.watch() ??
        Stream.value(const FavoritesSnapshot());
  },
  dependencies: [favoritesProvider],
);

final favoritesControllerProvider =
    NotifierProvider.autoDispose<FavoritesController, int?>(
      FavoritesController.new,
      dependencies: [favoritesProvider, favoritesSnapshotProvider],
    );

final favoriteSummaryProvider = FutureProvider.autoDispose
    .family<ComicSummary, FavoriteComic>((ref, comic) async {
      final snapshot = ref.watch(favoritesSnapshotProvider).asData?.value;
      final summary =
          snapshot?.summary(comic) ??
          ComicSummary(
            sourceId: comic.source,
            id: comic.comicId,
            title: comic.title,
          );
      if (comic.source == 'local') return summary;
      try {
        return (await ref.watch(comicsProvider).details(summary)).summary;
      } catch (_) {
        return summary;
      }
    }, dependencies: [favoritesSnapshotProvider, comicsProvider]);

final favoriteViewProvider = FutureProvider.autoDispose
    .family<FavoriteViewSettings, String>(
      (ref, key) async => FavoriteViewSettings.decode(
        await ref.watch(favoritesProvider)?.view(key),
      ),
      dependencies: [favoritesProvider],
    );

final networkFavoriteSourcesProvider =
    StreamProvider.autoDispose<List<CategorySource>>((ref) {
      final service = ref.watch(sourceCatalogProvider);
      if (service == null) return Stream.value([]);
      final stream = StreamController<List<CategorySource>>();
      String? previous;
      void changed() {
        final entries = service.model.favoriteSources;
        final signature = entries.map((s) => '${s.id}:${s.revision}').join('|');
        if (signature == previous) return;
        previous = signature;
        stream.add(entries);
      }

      service.addListener(changed);
      changed();
      ref.onDispose(() {
        service.removeListener(changed);
        stream.close();
      });
      return stream.stream;
    });

typedef NetworkFolderKey = ({String source, String revision});
final networkFavoriteFoldersProvider = FutureProvider.autoDispose
    .family<
      ({NetworkFavorites service, List<NetworkFavoriteFolder> folders}),
      NetworkFolderKey
    >((ref, key) async {
      final catalog = ref.watch(sourceCatalogProvider);
      if (catalog == null) throw StateError('漫画源不可用');
      final service = NetworkFavorites(await catalog.load(key.source));
      return (service: service, folders: await service.folders());
    });

typedef NetworkComicKey = ({
  String source,
  String revision,
  String folder,
  int page,
});
final networkFavoriteComicsProvider = FutureProvider.autoDispose
    .family<NetworkFavoritePage, NetworkComicKey>((ref, key) async {
      final value = await ref.watch(
        networkFavoriteFoldersProvider((
          source: key.source,
          revision: key.revision,
        )).future,
      );
      return value.service.page(key.folder, key.page);
    });

typedef NetworkBrowserKey = ({String source, String revision, String folder});

class NetworkBrowserState {
  const NetworkBrowserState({
    this.pagination = const ComicPaginationState(loading: true),
    this.items = const [],
  });
  final ComicPaginationState pagination;
  final List<NetworkFavoriteComic> items;
}

final networkFavoriteBrowserProvider = NotifierProvider.autoDispose
    .family<NetworkFavoriteBrowser, NetworkBrowserState, NetworkBrowserKey>(
      NetworkFavoriteBrowser.new,
    );

class NetworkFavoriteBrowser extends Notifier<NetworkBrowserState> {
  NetworkFavoriteBrowser(this.key);
  final NetworkBrowserKey key;
  ComicPaginationService? _pagination;
  @override
  NetworkBrowserState build() {
    final folders = ref.watch(
      networkFavoriteFoldersProvider((
        source: key.source,
        revision: key.revision,
      )),
    );
    final service = folders.asData?.value.service;
    if (service == null) {
      return NetworkBrowserState(
        pagination: ComicPaginationState(
          loading: !folders.hasError,
          error: folders.hasError ? '${folders.error}' : null,
        ),
      );
    }
    final pages = <ComicPage, NetworkFavoritePage>{};
    Future<ComicPage> fetch(int page, {String? cursor}) async {
      final value = await service.page(key.folder, page, cursor: cursor);
      final result = ComicPage(
        items: value.items.map((v) => v.summary),
        totalPages: value.totalPages,
        nextCursor: value.nextCursor,
        pagination: value.pagination,
      );
      pages[result] = value;
      return result;
    }

    final pagination = ComicPaginationService(
      (page) => fetch(page),
      fetchCursor: service.pagination == 'cursor'
          ? (cursor) => fetch(1, cursor: cursor)
          : null,
    );
    _pagination = pagination;
    void publish() {
      if (!ref.mounted || !identical(_pagination, pagination)) return;
      final current = pagination.state.current;
      pages.removeWhere(
        (page, _) => !pagination.state.pages.containsValue(page),
      );
      final page = pages[current];
      state = NetworkBrowserState(
        pagination: pagination.state,
        items: current == null ? [] : page?.items ?? [],
      );
    }

    pagination.addListener(publish);
    ref.onDispose(() {
      pagination.dispose();
      if (identical(_pagination, pagination)) _pagination = null;
    });
    scheduleMicrotask(() {
      if (ref.mounted && identical(_pagination, pagination)) {
        unawaited(pagination.load());
      }
    });
    return NetworkBrowserState(pagination: pagination.state);
  }

  Future<void> next() async => await _pagination?.next();
  Future<void> previous() async => await _pagination?.previous();
  Future<void> jumpTo(int page) async => await _pagination?.jumpTo(page);
  Future<void> retry() async => await _pagination?.retry();
  Future<void> refresh() async => await _pagination?.refresh();
}

class FavoritesController extends Notifier<int?> {
  bool _initialized = false;
  int? _selectedId;
  Favorites? _source;
  Set<int> _listIds = {};

  @override
  int? build() {
    final source = ref.watch(favoritesProvider);
    if (!identical(_source, source)) {
      _source = source;
      _initialized = false;
      _selectedId = null;
      _listIds = {};
    }
    final snapshot = ref.watch(favoritesSnapshotProvider).asData?.value;
    if (snapshot == null) return _selectedId;
    if (!_initialized) {
      _selectedId = snapshot.lastVisitedListId;
      _initialized = true;
    }
    final listIds = snapshot.lists.map((list) => list.id).toSet();
    if (_listIds.difference(listIds).isNotEmpty ||
        (_selectedId != null && !listIds.contains(_selectedId))) {
      _selectedId = null;
    }
    _listIds = listIds;
    return _selectedId;
  }

  Future<void> select(int? id) async {
    _initialized = true;
    state = _selectedId = id;
    await ref.read(favoritesProvider)?.rememberList(id);
  }

  Future<void> deleteList(int id) async =>
      ref.read(favoritesProvider)?.deleteList(id);

  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) async =>
      ref.read(favoritesProvider)?.remove(comics, listId: listId);
}
