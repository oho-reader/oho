import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database.dart';
import '../database/repositories/favorites.dart';
import '../database/repositories/history.dart';
import '../database/repositories/local.dart';
import '../models/favorites.dart';
import '../models/history.dart';
import '../models/comics.dart';
import '../models/reader.dart';

/// Application-owned dependencies, all using the same SQLite connection.
class AppDependencies {
  AppDependencies._(
    this.database,
    this.readerSettings,
    this.localComics,
    this.history,
    this.favorites,
  );

  final AppDatabase database;
  final ReaderSettingsModel readerSettings;
  final LocalCatalog? localComics;
  final History history;
  final Favorites favorites;
  Future<void>? _closing;

  static Future<AppDependencies> load() async {
    final database = AppDatabase();
    try {
      await database.open();
      final history = History(HistoryRepository(database));
      LocalCatalog? local;
      if (!kIsWeb) {
        final support = await getApplicationSupportDirectory();
        local = LocalCatalog(
          LocalCatalogRepository(database),
          Directory(p.join(support.path, 'local_comics')),
          history: history,
        );
        await local.initialize();
      }
      final readerSettings = await ReaderSettingsModel.load();
      return AppDependencies._(
        database,
        readerSettings,
        local,
        history,
        Favorites(FavoritesRepository(database)),
      );
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    readerSettings.dispose();
    await readerSettings.saved;
    await database.close();
  }
}
