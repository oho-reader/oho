import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/favorites/view_settings.dart';
import '../../models/sources/sources.dart';
import '../../services/favorites/network_favorites.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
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
  String? sort,
});
final networkFavoriteComicsProvider = FutureProvider.autoDispose
    .family<List<NetworkFavoriteComic>, NetworkComicKey>((ref, key) async {
      var cancelled = false;
      ref.onDispose(() => cancelled = true);
      final value = await ref.watch(
        networkFavoriteFoldersProvider((
          source: key.source,
          revision: key.revision,
        )).future,
      );
      return value.service.comics(
        key.folder,
        sort: key.sort,
        cancelled: () => cancelled,
      );
    });

class FavoritesController extends Notifier<int?> {
  bool _initialized = false;
  int? _selectedId;
  Favorites? _source;

  @override
  int? build() {
    final source = ref.watch(favoritesProvider);
    if (!identical(_source, source)) {
      _source = source;
      _initialized = false;
      _selectedId = null;
    }
    final snapshot = ref.watch(favoritesSnapshotProvider).asData?.value;
    if (snapshot == null) return _selectedId;
    if (!_initialized) {
      _selectedId = snapshot.defaultListId;
      _initialized = true;
    }
    if (_selectedId != null &&
        !snapshot.lists.any((list) => list.id == _selectedId)) {
      _selectedId = null;
    }
    return _selectedId;
  }

  void select(int? id) {
    _initialized = true;
    state = _selectedId = id;
  }

  Future<void> setDefault(int? id) async =>
      ref.read(favoritesProvider)?.setDefault(id);

  Future<void> deleteList(int id) async =>
      ref.read(favoritesProvider)?.deleteList(id);

  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) async =>
      ref.read(favoritesProvider)?.remove(comics, listId: listId);
}
