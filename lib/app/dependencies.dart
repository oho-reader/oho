import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database.dart';
import '../database/repositories/favorites.dart';
import '../database/repositories/history.dart';
import '../database/repositories/local.dart';
import '../database/repositories/sources.dart';
import '../models/favorites.dart';
import '../models/history.dart';
import '../models/comics.dart';
import '../models/reader.dart';
import '../models/sources.dart';

/// Application-owned dependencies, all using the same SQLite connection.
class AppDependencies {
  AppDependencies._(
    this.database,
    this.readerSettings,
    this.localComics,
    this.history,
    this.favorites,
    this.sources,
  );

  final AppDatabase database;
  final ReaderSettingsModel readerSettings;
  final LocalCatalog? localComics;
  final History history;
  final Favorites favorites;
  final SourceCatalog sources;
  Future<void>? _closing;

  static Future<AppDependencies> load() async {
    final database = AppDatabase();
    SourceCatalog? sources;
    try {
      await database.open();
      final history = History(HistoryRepository(database));
      final support = await getApplicationSupportDirectory();
      final local = LocalCatalog(
        LocalCatalogRepository(database),
        Directory(p.join(support.path, 'local_comics')),
        history: history,
      );
      await local.initialize();
      sources = SourceCatalog(
        SourcesRepository(database),
        Directory(p.join(support.path, 'sources')),
      );
      await sources.initialize();
      final readerSettings = await ReaderSettingsModel.load();
      return AppDependencies._(
        database,
        readerSettings,
        local,
        history,
        Favorites(FavoritesRepository(database)),
        sources,
      );
    } catch (_) {
      await sources?.close();
      await database.close();
      rethrow;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    readerSettings.dispose();
    await readerSettings.saved;
    await sources.close();
    await database.close();
  }
}
