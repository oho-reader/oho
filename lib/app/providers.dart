import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database.dart';
import '../database/repositories/comic_metadata.dart';
import '../models/comics/metadata.dart';
import '../models/tag_translation/tag_translation.dart';
import '../database/repositories/preferences.dart';
import '../services/categories/categories.dart';
import '../services/explore/explore.dart';
import '../services/search/search.dart';
import '../services/downloads/downloads.dart';
import '../models/favorites/favorites.dart';
import '../models/history/history.dart';
import '../models/home/home.dart';
import '../services/comics/comics.dart';
import '../services/comics/cache.dart';
import '../services/comics/cache_retention.dart';
import '../models/reader/reader.dart';
import '../models/read_later/read_later.dart';
import '../services/source/catalog.dart';
import '../models/theme/theme.dart';
import '../models/search/search_settings.dart';

// The application owns these resources; providers expose, but do not close them.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('Database has not been initialized'),
);

final readerSettingsModelProvider = Provider<ReaderSettingsModel>(
  (ref) => throw StateError('Reader settings have not been initialized'),
);

final themeSettingsModelProvider = Provider<ThemeSettingsModel>((ref) {
  final model = ThemeSettingsModel(
    store: ref.watch(preferencesRepositoryProvider),
  );
  ref.onDispose(model.dispose);
  return model;
});

final homeSettingsModelProvider = Provider<HomeSettingsModel>((ref) {
  final model = HomeSettingsModel(
    store: ref.watch(preferencesRepositoryProvider),
  );
  ref.onDispose(model.dispose);
  return model;
});

final searchSettingsModelProvider = FutureProvider<SearchSettingsModel>((
  ref,
) async {
  final model = await SearchSettingsModel.load(
    ref.watch(preferencesRepositoryProvider),
  );
  if (!ref.mounted) {
    model.dispose();
    throw StateError('Search settings provider was disposed');
  }
  ref.onDispose(model.dispose);
  return model;
});

final preferencesRepositoryProvider = Provider<PreferencesRepository>(
  (ref) => PreferencesRepository(),
);

final tagTranslationProvider = Provider<TagTranslationModel?>((ref) => null);

final sourceCatalogProvider = Provider<SourceService?>((ref) => null);
final sourcesModelProvider = Provider<SourcesModel?>(
  (ref) => ref.watch(sourceCatalogProvider)?.model,
);
final downloadsModelProvider = Provider<DownloadsModel?>(
  (ref) => ref.watch(downloadsProvider)?.model,
);
final localComicsModelProvider = Provider<LocalComicsModel?>(
  (ref) => ref.watch(localCatalogProvider)?.model,
);

final comicCacheProvider = Provider<ComicCache>((ref) {
  final cache = ComicCache();
  ref.onDispose(() {
    cache.close();
  });
  return cache;
});

final sharedComicCacheProvider = Provider<ComicCache>((ref) {
  final cache = ref.watch(comicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
  void sync() => cache.syncSources({
    for (final source in sources?.model.categorySources ?? <CategorySource>[])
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

final exploreCatalogProvider = FutureProvider<ExploreService?>((ref) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
  if (sources == null) return null;
  final model = await ExploreCatalogModel.load(
    sources.model,
    ref.watch(preferencesRepositoryProvider),
  );
  final service = ExploreService(sources, model, cache: cache);
  if (!ref.mounted) {
    service.dispose();
    return null;
  }
  ref.onDispose(service.dispose);
  return service;
});

final categoryCatalogProvider = FutureProvider<CategoryService?>((ref) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
  if (sources == null) return null;
  final model = await CategoryCatalogModel.load(
    sources.model,
    ref.watch(preferencesRepositoryProvider),
  );
  final service = CategoryService(sources, model, cache: cache);
  if (!ref.mounted) {
    service.dispose();
    return null;
  }
  ref.onDispose(service.dispose);
  return service;
});

final searchCatalogProvider = FutureProvider<SearchService?>((ref) async {
  final cache = ref.watch(sharedComicCacheProvider);
  final sources = ref.watch(sourceCatalogProvider);
  if (sources == null) return null;
  final model = await SearchCatalogModel.load(
    sources.model,
    ref.watch(preferencesRepositoryProvider),
  );
  final service = SearchService(sources, model, cache: cache);
  if (!ref.mounted) {
    service.dispose();
    return null;
  }
  ref.onDispose(service.dispose);
  return service;
});
final localCatalogProvider = Provider<LocalComicsService?>((ref) => null);
final downloadsProvider = Provider<DownloadService?>((ref) => null);

/// The same comic interface is used by local lists, Explore and details.
final comicsProvider = Provider<ComicsService>(
  (ref) => ComicsService(
    local: ref.watch(localCatalogProvider),
    sources: ref.watch(sourceCatalogProvider),
    downloads: ref.watch(downloadsProvider),
    cache: ref.watch(sharedComicCacheProvider),
    saveRefreshedSummary: (summary) =>
        ComicMetadata(ComicMetadataRepository(ref.read(databaseProvider)))
            .replace(summary),
  ),
  dependencies: [
    localCatalogProvider,
    sourceCatalogProvider,
    downloadsProvider,
    sharedComicCacheProvider,
  ],
);

final readLaterProvider = Provider<ReadLater?>((ref) => null);
final favoritesProvider = Provider<Favorites?>((ref) => null);
final historyProvider = Provider<History?>(
  (ref) => ref.watch(localCatalogProvider)?.history,
);
