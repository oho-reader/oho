import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database.dart';
import '../models/downloads.dart';
import '../models/favorites.dart';
import '../models/history.dart';
import '../models/home.dart';
import '../models/comics.dart';
import '../models/reader.dart';
import '../models/read_later.dart';
import '../models/sources.dart';
import '../models/theme.dart';

// The application owns these resources; providers expose, but do not close them.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('Database has not been initialized'),
);

final readerSettingsModelProvider = Provider<ReaderSettingsModel>(
  (ref) => throw StateError('Reader settings have not been initialized'),
);

final themeSettingsModelProvider = Provider<ThemeSettingsModel>((ref) {
  final model = ThemeSettingsModel();
  ref.onDispose(model.dispose);
  return model;
});

final homeSettingsModelProvider = Provider<HomeSettingsModel>((ref) {
  final model = HomeSettingsModel();
  ref.onDispose(model.dispose);
  return model;
});

final sourceCatalogProvider = Provider<SourceCatalog?>((ref) => null);
final localCatalogProvider = Provider<LocalCatalog?>((ref) => null);
final downloadsProvider = Provider<Downloads?>((ref) => null);

/// The same comic interface is used by local lists, Explore and details.
final comicsProvider = Provider<Comics>(
  (ref) => Comics(
    local: ref.watch(localCatalogProvider),
    sources: ref.watch(sourceCatalogProvider),
    downloads: ref.watch(downloadsProvider),
  ),
  dependencies: [
    localCatalogProvider,
    sourceCatalogProvider,
    downloadsProvider,
  ],
);

final readLaterProvider = Provider<ReadLater?>((ref) => null);
final favoritesProvider = Provider<Favorites?>((ref) => null);
final historyProvider = Provider<History?>(
  (ref) => ref.watch(localCatalogProvider)?.history,
);
