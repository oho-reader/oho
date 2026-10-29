import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database.dart';
import '../database/repositories/downloads.dart';
import '../database/repositories/favorites.dart';
import '../database/repositories/history.dart';
import '../database/repositories/local.dart';
import '../database/repositories/sources.dart';
import '../models/downloads.dart';
import '../models/favorites.dart';
import '../models/history.dart';
import '../models/home.dart';
import '../models/comics.dart';
import '../models/reader.dart';
import '../models/sources.dart';
import '../models/theme.dart';

/// Application-owned dependencies, all using the same SQLite connection.
class AppDependencies {
  AppDependencies._(
    this.database,
    this.readerSettings,
    this.themeSettings,
    this.homeSettings,
    this.localComics,
    this.history,
    this.favorites,
    this.sources,
    this.downloads,
  );

  final AppDatabase database;
  final ReaderSettingsModel readerSettings;
  final ThemeSettingsModel themeSettings;
  final HomeSettingsModel homeSettings;
  final LocalCatalog? localComics;
  final History history;
  final Favorites favorites;
  final SourceCatalog sources;
  final Downloads downloads;
  Future<void>? _closing;

  static Future<AppDependencies> load() async {
    final database = AppDatabase();
    SourceCatalog? sources;
    Downloads? downloads;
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
      downloads = Downloads(
        DownloadsRepository(database),
        Directory(p.join(support.path, 'downloads')),
        loadChapter: Comics(sources: sources).chapter,
      );
      await downloads.initialize();
      final readerSettings = await ReaderSettingsModel.load();
      final themeSettings = await ThemeSettingsModel.load();
      final homeSettings = await HomeSettingsModel.load();
      return AppDependencies._(
        database,
        readerSettings,
        themeSettings,
        homeSettings,
        local,
        history,
        Favorites(FavoritesRepository(database)),
        sources,
        downloads,
      );
    } catch (_) {
      await downloads?.close();
      await sources?.close();
      await database.close();
      rethrow;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    readerSettings.dispose();
    await readerSettings.saved;
    themeSettings.dispose();
    await themeSettings.saved;
    homeSettings.dispose();
    await homeSettings.saved;
    await downloads.close();
    await sources.close();
    await database.close();
  }
}
