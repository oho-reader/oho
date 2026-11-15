import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';

final favoriteViewProvider = FutureProvider.autoDispose
    .family<FavoriteViewSettings, String>(
      (ref, key) async => FavoriteViewSettings.decode(
        await ref.watch(favoritesRepositoryProvider)?.view(key),
      ),
      dependencies: [favoritesRepositoryProvider],
    );

final networkFavoriteSourcesProvider =
    StreamProvider.autoDispose<List<CategorySource>>((ref) {
      final service = ref.watch(sourceRepositoryProvider);
      if (service == null) return Stream.value([]);
      final stream = StreamController<List<CategorySource>>();
      String? previous;
      void changed() {
        final entries = service.registry.favoriteSources;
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
final networkFavoriteServiceProvider = FutureProvider.autoDispose
    .family<SourceFavoritesRepository, NetworkFolderKey>((ref, key) async {
      final catalog = ref.watch(sourceRepositoryProvider);
      if (catalog == null) throw StateError('漫画源不可用');
      return SourceFavoritesRepository.load(catalog, key.source);
    });

final networkFavoriteFoldersProvider = FutureProvider.autoDispose
    .family<
      ({
        SourceFavoritesRepository service,
        List<NetworkFavoriteFolder> folders,
      }),
      NetworkFolderKey
    >((ref, key) async {
      final service = await ref.watch(
        networkFavoriteServiceProvider(key).future,
      );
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
  ComicPaginationViewModel? _pagination;
  @override
  NetworkBrowserState build() {
    final serviceState = ref.watch(
      networkFavoriteServiceProvider((
        source: key.source,
        revision: key.revision,
      )),
    );
    final service = serviceState.asData?.value;
    if (service == null) {
      return NetworkBrowserState(
        pagination: ComicPaginationState(
          loading: !serviceState.hasError,
          error: serviceState.hasError ? '${serviceState.error}' : null,
        ),
      );
    }
    Future<ComicPage> fetch(
      int page, {
      String? cursor,
      ComicSeekRequest? seek,
    }) async => (await service.page(
      key.folder,
      page,
      cursor: cursor,
      seek: seek,
    )).comicPage;

    final log = ref.read(appLogProvider);
    final pagination = ComicPaginationViewModel(
      (page) => fetch(page),
      onError: (error, stack) => log.failure(
        'favorites',
        'Load network favorite page failed',
        error,
        stack,
        sourceId: key.source,
      ),
      retainOnRefresh: true,
      cursorCache: ref.watch(sharedComicCacheProvider).cursorList([
        key.source,
        key.revision,
        'favorites',
        key.folder,
      ]),
      fetchSeek: service.pagination == 'cursor'
          ? (seek) => fetch(1, seek: seek)
          : null,
      fetchCursor: service.pagination == 'cursor'
          ? (cursor) => fetch(1, cursor: cursor)
          : null,
    );
    _pagination = pagination;
    void publish() {
      if (!ref.mounted || !identical(_pagination, pagination)) return;
      final current = pagination.state.current;
      state = NetworkBrowserState(
        pagination: pagination.state,
        items: NetworkFavoritePage.itemsFor(current),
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
  Future<void> seek(ComicSeekRequest request) async =>
      await _pagination?.seek(request);
  Future<void> retry() async => await _pagination?.retry();
  Future<void> refresh() async => await _pagination?.refresh();
}
