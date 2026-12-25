import 'dart:async';

import 'package:oho/data/preferences/following_preferences.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/data/repositories/following_check_coordinator.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/repositories/category_repository.dart';
import 'package:oho/data/repositories/image_favorites_repository.dart';
import 'package:oho/data/services/images/favorite_images.dart';
import 'package:oho/data/stores/image_favorites_store.dart';
import 'package:oho/data/repositories/app_lock_repository.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/repositories/comic_export_coordinator.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/repositories/comic_cache_retention.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/explore_repository.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/preferences/category_preferences.dart';
import 'package:oho/data/preferences/comic_card_preferences.dart';
import 'package:oho/data/preferences/comment_filter_preferences.dart';
import 'package:oho/data/preferences/explore_preferences.dart';
import 'package:oho/data/preferences/home_preferences.dart';
import 'package:oho/data/preferences/favorite_preferences.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/preferences/search_preferences.dart';
import 'package:oho/data/preferences/search_filter_preferences.dart';
import 'package:oho/data/preferences/theme_preferences.dart';
import 'package:oho/data/repositories/read_later_repository.dart';
import 'package:oho/data/repositories/remote_source_repository.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/source.dart';

// A standalone scope owns its memory logger. Application overrides borrow the
// process logger, whose lifetime is managed by AppBootstrap.
final appLogProvider = Provider<AppLog>((ref) {
  final log = AppLog();
  ref.onDispose(() => unawaited(log.close()));
  return log;
});

final diagnosticsRepositoryProvider =
    Provider.family<DiagnosticsRepository, AppLog>(
      (ref, log) => DiagnosticsRepository(log),
    );

// The application owns these resources; providers expose, but do not close them.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('Database has not been initialized'),
);

final backupRepositoryProvider = Provider<BackupRepository>(
  (ref) => BackupRepository(
    BackupStore(ref.watch(databaseProvider)),
    ref.watch(preferencesStoreProvider),
    sources: ref.watch(sourceRepositoryProvider),
    remoteSources: ref.watch(remoteSourceRepositoryProvider),
    log: ref.watch(appLogProvider),
  ),
  dependencies: [
    appLogProvider,
    databaseProvider,
    preferencesStoreProvider,
    sourceRepositoryProvider,
    remoteSourceRepositoryProvider,
  ],
);

final imageFavoritesRepositoryProvider = Provider<ImageFavoritesRepository>(
  (ref) => ImageFavoritesRepository(
    ImageFavoritesStore(ref.watch(databaseProvider)),
    FavoriteImages(),
    ref.watch(comicRepositoryProvider),
  ),
  dependencies: [databaseProvider, comicRepositoryProvider],
);

final appLockProvider = Provider<AppLockRepository?>((ref) => null);

final readerPreferencesProvider = Provider<ReaderPreferences>(
  (ref) => throw StateError('Reader settings have not been initialized'),
);

final themePreferencesProvider = Provider<ThemePreferences>((ref) {
  final model = ThemePreferences(
    store: ref.watch(preferencesStoreProvider),
    log: ref.watch(appLogProvider),
  );
  ref.onDispose(model.dispose);
  return model;
});

final comicCardPreferencesProvider = Provider<ComicCardPreferences>((ref) {
  final model = ComicCardPreferences(
    store: ref.watch(preferencesStoreProvider),
    log: ref.watch(appLogProvider),
  );
  ref.onDispose(model.dispose);
  return model;
});

final homePreferencesProvider = Provider<HomePreferences>((ref) {
  final model = HomePreferences(
    store: ref.watch(preferencesStoreProvider),
    log: ref.watch(appLogProvider),
  );
  ref.onDispose(model.dispose);
  return model;
});

final favoritePreferencesProvider = FutureProvider<FavoritePreferences>((
  ref,
) async {
  final model = await FavoritePreferences.load(
    ref.watch(preferencesStoreProvider),
  );
  if (!ref.mounted) {
    model.dispose();
    throw StateError('Favorite settings provider was disposed');
  }
  ref.onDispose(model.dispose);
  return model;
});

final searchFilterPreferencesProvider = FutureProvider<SearchFilterPreferences>(
  (ref) async {
    final model = await SearchFilterPreferences.load(
      ref.watch(preferencesStoreProvider),
    );
    if (!ref.mounted) {
      model.dispose();
      throw StateError('Search settings provider was disposed');
    }
    ref.onDispose(model.dispose);
    return model;
  },
);

final commentFilterPreferencesProvider =
    FutureProvider<CommentFilterPreferences>((ref) async {
      final model = await CommentFilterPreferences.load(
        ref.watch(preferencesStoreProvider),
      );
      if (!ref.mounted) {
        model.dispose();
        throw StateError('Comment settings provider was disposed');
      }
      ref.onDispose(model.dispose);
      return model;
    });

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => PreferencesStore.logged(ref.watch(appLogProvider)),
);

final tagTranslationProvider = Provider<TagTranslationRepository?>(
  (ref) => null,
);

final sourceRepositoryProvider = Provider<SourceRepository?>((ref) => null);
final remoteSourceRepositoryProvider = Provider<RemoteSourceRepository?>(
  (ref) => null,
);
final sourceRegistryProvider = Provider<SourceRegistry?>(
  (ref) => ref.watch(sourceRepositoryProvider)?.registry,
  dependencies: [sourceRepositoryProvider],
);

final comicCacheProvider = Provider<ComicCache>((ref) {
  final cache = ComicCache(log: ref.watch(appLogProvider));
  ref.onDispose(() => unawaited(cache.close()));
  return cache;
});

final coverCacheProvider = Provider<CoverCache>((ref) {
  final cache = CoverCache(log: ref.watch(appLogProvider));
  ref.onDispose(() => unawaited(cache.close()));
  return cache;
});

final sharedComicCacheProvider = Provider<ComicCache>((ref) {
  final cache = ref.watch(comicCacheProvider);
  final covers = ref.watch(coverCacheProvider);
  final sources = ref.watch(sourceRepositoryProvider);
  void sync() => cache.syncSources({
    for (final source
        in sources?.registry.categorySources ?? <CategorySource>[])
      source.id: source.revision,
  });
  sync();
  sources?.addListener(sync);
  final retention = ComicCacheRetention(
    cache,
    covers: covers,
    favorites: ref.watch(favoritesRepositoryProvider),
    history: ref.watch(historyRepositoryProvider),
    readLater: ref.watch(readLaterRepositoryProvider),
    following: ref.watch(followingRepositoryProvider),
    downloads: ref.watch(downloadRepositoryProvider),
    onError: (error, stack) => FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'comic cache retention',
      ),
    ),
  );
  ref.onDispose(() {
    sources?.removeListener(sync);
    unawaited(retention.close());
  });
  return cache;
});

final exploreRepositoryProvider = FutureProvider<ExploreRepository?>((
  ref,
) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceRepositoryProvider);
  if (sources == null) return null;
  final model = await ExplorePreferences.load(
    sources.registry,
    ref.watch(preferencesStoreProvider),
  );
  final service = ExploreRepository(sources, model, cache: cache);
  if (!ref.mounted) {
    service.dispose();
    return null;
  }
  ref.onDispose(service.dispose);
  return service;
});

final categoryRepositoryProvider = FutureProvider<CategoryRepository?>((
  ref,
) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceRepositoryProvider);
  if (sources == null) return null;
  final model = await CategoryPreferences.load(
    sources.registry,
    ref.watch(preferencesStoreProvider),
  );
  final service = CategoryRepository(sources, model, cache: cache);
  if (!ref.mounted) {
    service.dispose();
    return null;
  }
  ref.onDispose(service.dispose);
  return service;
});

final searchRepositoryProvider = FutureProvider<SearchRepository?>((ref) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceRepositoryProvider);
  if (sources == null) return null;
  final model = await SearchPreferences.load(
    sources.registry,
    ref.watch(preferencesStoreProvider),
  );
  final service = SearchRepository(sources, model, cache: cache);
  if (!ref.mounted) {
    service.dispose();
    return null;
  }
  ref.onDispose(service.dispose);
  return service;
});

typedef SourceFavoritesKey = ({String source, String revision});

final sourceFavoritesRepositoryProvider = FutureProvider.autoDispose
    .family<SourceFavoritesRepository, SourceFavoritesKey>((ref, key) async {
      final catalog = ref.watch(sourceRepositoryProvider);
      if (catalog == null) throw StateError('漫画源不可用');
      return SourceFavoritesRepository.load(
        catalog,
        key.source,
        cache: ref.watch(sharedComicCacheProvider),
      );
    });
final comicExportProvider = Provider<ComicExportCoordinator>(
  (ref) => ComicExportCoordinator(
    ref.watch(importedComicsRepositoryProvider),
    ref.watch(downloadRepositoryProvider),
    log: ref.watch(appLogProvider),
    sources: ref.watch(sourceRepositoryProvider)?.registry,
  ),
  dependencies: [
    importedComicsRepositoryProvider,
    downloadRepositoryProvider,
    sourceRepositoryProvider,
  ],
);

final importedComicsRepositoryProvider = Provider<ImportedComicsRepository?>(
  (ref) => null,
);
final downloadRepositoryProvider = Provider<DownloadRepository?>((ref) => null);

/// The same comic interface is used by local lists, Explore and details.
final comicRepositoryProvider = Provider<ComicRepository>(
  (ref) => ComicRepository(
    log: ref.watch(appLogProvider),
    local: ref.watch(importedComicsRepositoryProvider),
    sources: ref.watch(sourceRepositoryProvider),
    downloads: ref.watch(downloadRepositoryProvider),
    cache: ref.watch(sharedComicCacheProvider),
    covers: ref.watch(coverCacheProvider),
    following: ref.watch(followingRepositoryProvider),
  ),
  dependencies: [
    appLogProvider,
    followingRepositoryProvider,
    importedComicsRepositoryProvider,
    sourceRepositoryProvider,
    downloadRepositoryProvider,
    sharedComicCacheProvider,
    coverCacheProvider,
  ],
);

final followingRepositoryProvider = Provider<FollowingRepository?>(
  (ref) => null,
);

final followingPreferencesProvider = Provider<FollowingPreferences>(
  (ref) => FollowingPreferences(ref.watch(preferencesStoreProvider)),
);

final followingCheckProvider = Provider<FollowingCheckCoordinator?>(
  (ref) {
    final following = ref.watch(followingRepositoryProvider);
    if (following == null) return null;
    final catalog = ref.watch(comicRepositoryProvider);
    final coordinator = FollowingCheckCoordinator(
      following,
      ref.watch(followingPreferencesProvider),
      (comic) async {
        await catalog.details(comic);
      },
    );
    ref.onDispose(coordinator.dispose);
    return coordinator;
  },
  dependencies: [
    followingRepositoryProvider,
    comicRepositoryProvider,
    followingPreferencesProvider,
  ],
);

final readLaterRepositoryProvider = Provider<ReadLaterRepository?>(
  (ref) => null,
);
final favoritesRepositoryProvider = Provider<FavoritesRepository?>(
  (ref) => null,
);
final historyRepositoryProvider = Provider<HistoryRepository?>(
  (ref) => ref.watch(importedComicsRepositoryProvider)?.history,
);
