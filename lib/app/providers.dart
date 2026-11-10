import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/repositories/categories.dart';
import 'package:oho/data/repositories/app_lock.dart';
import 'package:oho/data/repositories/backup.dart';
import 'package:oho/data/repositories/comic_transfer.dart';
import 'package:oho/data/services/database/backup.dart';
import 'package:oho/data/repositories/diagnostics.dart';
import 'package:oho/data/repositories/comics/cache_retention.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/repositories/downloads/queue.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/explore.dart';
import 'package:oho/data/repositories/favorites.dart';
import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/repositories/preferences/categories.dart';
import 'package:oho/data/repositories/preferences/comic_cards.dart';
import 'package:oho/data/repositories/preferences/comment_filters.dart';
import 'package:oho/data/repositories/preferences/explore.dart';
import 'package:oho/data/repositories/preferences/home.dart';
import 'package:oho/data/repositories/preferences/reader.dart';
import 'package:oho/data/repositories/preferences/search.dart';
import 'package:oho/data/repositories/preferences/search_filters.dart';
import 'package:oho/data/repositories/preferences/theme.dart';
import 'package:oho/data/repositories/read_later.dart';
import 'package:oho/data/repositories/search.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/repositories/tag_translation.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/database/comic_snapshots.dart';
import 'package:oho/data/services/database/database.dart';
import 'package:oho/data/services/preferences.dart';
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
  ),
  dependencies: [databaseProvider, preferencesStoreProvider],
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
  (ref) => PreferencesStore(),
);

final tagTranslationProvider = Provider<TagTranslationRepository?>(
  (ref) => null,
);

final sourceCatalogProvider = Provider<SourceRepository?>((ref) => null);
final sourceRegistryProvider = Provider<SourceRegistry?>(
  (ref) => ref.watch(sourceCatalogProvider)?.registry,
);
final downloadQueueProvider = Provider<DownloadQueue?>(
  (ref) => ref.watch(downloadsProvider)?.queue,
);

final comicCacheProvider = Provider<ComicCache>((ref) {
  final cache = ComicCache(log: ref.watch(appLogProvider));
  ref.onDispose(() {
    cache.close();
  });
  return cache;
});

final sharedComicCacheProvider = Provider<ComicCache>((ref) {
  final cache = ref.watch(comicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
  void sync() => cache.syncSources({
    for (final source
        in sources?.registry.categorySources ?? <CategorySource>[])
      source.id: source.revision,
  });
  sync();
  sources?.addListener(sync);
  final retention = ComicCacheRetention(
    cache,
    favorites: ref.watch(favoritesProvider),
    history: ref.watch(historyProvider),
    readLater: ref.watch(readLaterProvider),
    downloads: ref.watch(downloadsProvider),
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

final exploreCatalogProvider = FutureProvider<ExploreRepository?>((ref) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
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

final categoryCatalogProvider = FutureProvider<CategoryRepository?>((
  ref,
) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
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

final searchCatalogProvider = FutureProvider<SearchRepository?>((ref) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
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
final comicTransferRepositoryProvider = Provider<ComicTransferRepository>(
  (ref) => ComicTransferRepository(
    ref.watch(localCatalogProvider),
    ref.watch(downloadsProvider),
    log: ref.watch(appLogProvider),
  ),
  dependencies: [localCatalogProvider, downloadsProvider],
);

final localCatalogProvider = Provider<ImportedComicsRepository?>((ref) => null);
final downloadsProvider = Provider<DownloadRepository?>((ref) => null);

/// The same comic interface is used by local lists, Explore and details.
final comicsProvider = Provider<ComicRepository>(
  (ref) => ComicRepository(
    local: ref.watch(localCatalogProvider),
    sources: ref.watch(sourceCatalogProvider),
    downloads: ref.watch(downloadsProvider),
    cache: ref.watch(sharedComicCacheProvider),
    snapshots: ComicSnapshotsStore(ref.read(databaseProvider)),
  ),
  dependencies: [
    localCatalogProvider,
    sourceCatalogProvider,
    downloadsProvider,
    sharedComicCacheProvider,
    databaseProvider,
  ],
);

final readLaterProvider = Provider<ReadLaterRepository?>((ref) => null);
final favoritesProvider = Provider<FavoritesRepository?>((ref) => null);
final historyProvider = Provider<HistoryRepository?>(
  (ref) => ref.watch(localCatalogProvider)?.history,
);
