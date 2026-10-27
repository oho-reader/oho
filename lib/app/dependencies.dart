import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/database.dart';
import '../database/repositories/favorites.dart';
import '../database/repositories/history.dart';
import '../database/repositories/local.dart';
import '../io/files/comics.dart';
import '../io/preferences/reader.dart';
import '../library/favorites.dart';
import '../library/history.dart';
import '../local/catalog.dart';
import '../preferences/reader.dart';

/// Application-owned dependencies, all using the same SQLite connection.
class AppDependencies {
  AppDependencies._(
    this._database,
    this.preferences,
    this.localComics,
    this.history,
    this.favorites,
  );

  final AppDatabase _database;
  final ReaderPreferences preferences;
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
          ComicStorage(Directory(p.join(support.path, 'local_comics'))),
          history: history,
        );
        await local.initialize();
      }
      final preferences = await ReaderPreferences.load(ReaderSettingsStorage());
      return AppDependencies._(
        database,
        preferences,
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
    preferences.dispose();
    await preferences.saved;
    await _database.close();
  }
}
