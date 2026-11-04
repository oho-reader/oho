import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:oho/data/repositories/downloads/queue.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/favorites.dart';
import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/repositories/preferences/home.dart';
import 'package:oho/data/repositories/preferences/reader.dart';
import 'package:oho/data/repositories/preferences/theme.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/repositories/tag_translation.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/database/database.dart';
import 'package:oho/data/services/database/downloads.dart';
import 'package:oho/data/services/database/favorites.dart';
import 'package:oho/data/services/database/history.dart';
import 'package:oho/data/services/database/local_comics.dart';
import 'package:oho/data/services/database/sources.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/data/services/sources/runtime/images.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/services/tags/dictionary.dart';
import 'package:oho/app/source_interaction.dart';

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
    this.sourceWebView,
    this.tagTranslation,
    this.comicCache,
  );

  final ComicCache comicCache;
  final TagTranslationRepository tagTranslation;
  final AppDatabase database;
  final ReaderPreferences readerSettings;
  final ThemePreferences themeSettings;
  final HomePreferences homeSettings;
  final ImportedComicsRepository? localComics;
  final HistoryRepository history;
  final FavoritesRepository favorites;
  final SourceRepository sources;
  final DownloadRepository downloads;
  final SourceWebViewNavigation sourceWebView;
  Future<void>? _closing;

  static Future<AppDependencies> load() async {
    final database = AppDatabase();
    SourceRepository? sources;
    DownloadRepository? downloads;
    TagTranslationRepository? tagTranslation;
    ComicCache? comicCache;
    try {
      await database.open();
      final preferences = PreferencesStore();
      final history = HistoryRepository(HistoryStore(database));
      final support = await getApplicationSupportDirectory();
      final local = ImportedComicsRepository(
        LocalComicsStore(database),
        Directory(p.join(support.path, 'local_comics')),
        history: history,
      );
      await local.initialize();
      final sourceWebView = SourceWebViewNavigation();
      sources = SourceRepository(
        SourceRegistry(SourcesStore(database), secrets: SecureSourceSecrets()),
        Directory(p.join(support.path, 'sources')),
        runtimeFactory: JsfSourceRuntime.start,
        interact: sourceWebView.open,
        composeImage: SourceImageHost().call,
      );
      await sources.initialize();
      comicCache = ComicCache(
        directory: Directory(p.join(support.path, 'comic_cache')),
      );
      await comicCache.initialize();
      downloads = DownloadRepository(
        DownloadQueue(DownloadsStore(database), preferences: preferences),
        Directory(p.join(support.path, 'downloads')),
        sources: sources,
      );
      await downloads.initialize();
      final readerSettings = await ReaderPreferences.load(preferences);
      final themeSettings = await ThemePreferences.load(preferences);
      final homeSettings = await HomePreferences.load(preferences);
      tagTranslation = TagTranslationRepository(
        preferences: preferences,
        cache: TranslationCache(
          Directory(p.join(support.path, 'tag_translation')),
        ),
        downloader: TranslationDownloader(GithubTranslationTransport()),
      );
      await tagTranslation.restore();
      unawaited(tagTranslation.ensureInitialized());
      return AppDependencies._(
        database,
        readerSettings,
        themeSettings,
        homeSettings,
        local,
        history,
        FavoritesRepository(FavoritesStore(database)),
        sources,
        downloads,
        sourceWebView,
        tagTranslation,
        comicCache,
      );
    } catch (_) {
      await comicCache?.close();
      await tagTranslation?.close();
      try {
        await downloads?.close();
      } finally {
        try {
          await sources?.close();
        } finally {
          await database.close();
        }
      }
      rethrow;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    await comicCache.close();
    await tagTranslation.close();
    readerSettings.dispose();
    await readerSettings.saved;
    themeSettings.dispose();
    await themeSettings.saved;
    homeSettings.dispose();
    await homeSettings.saved;
    try {
      await downloads.close();
    } finally {
      try {
        await sources.close();
      } finally {
        await database.close();
      }
    }
  }
}
