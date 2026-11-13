import 'dart:async';

import 'package:oho/data/repositories/comic_content.dart';
import 'package:oho/data/services/database/comic_snapshots.dart';

import 'dart:io';

import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:oho/data/repositories/app_lock.dart';
import 'package:oho/data/services/app_privacy.dart';
import 'package:path_provider/path_provider.dart';
import 'package:oho/data/repositories/downloads/queue.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/favorites.dart';
import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/repositories/preferences/comic_cards.dart';
import 'package:oho/data/repositories/preferences/home.dart';
import 'package:oho/data/repositories/preferences/reader.dart';
import 'package:oho/data/repositories/preferences/theme.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/repositories/tag_translation.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/logging/log.dart';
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
    this.appLock,
    this.readerSettings,
    this.themeSettings,
    this.homeSettings,
    this.comicCardSettings,
    this.localComics,
    this.history,
    this.favorites,
    this.sources,
    this.downloads,
    this.sourceWebView,
    this.tagTranslation,
    this.comicCache,
  );

  final AppLockRepository appLock;
  final ComicCache comicCache;
  final TagTranslationRepository tagTranslation;
  final AppDatabase database;
  final ReaderPreferences readerSettings;
  final ThemePreferences themeSettings;
  final HomePreferences homeSettings;
  final ComicCardPreferences comicCardSettings;
  final ImportedComicsRepository? localComics;
  final HistoryRepository history;
  final FavoritesRepository favorites;
  final SourceRepository sources;
  final DownloadRepository downloads;
  final SourceWebViewNavigation sourceWebView;
  Future<void>? _closing;

  static Future<AppDependencies> load({required AppLog log}) async {
    final database = AppDatabase();
    SourceRepository? sources;
    DownloadRepository? downloads;
    TagTranslationRepository? tagTranslation;
    ComicCache? comicCache;
    AppLockRepository? appLock;
    try {
      await database.open();
      final preferences = PreferencesStore();
      appLock = await AppLockRepository.load(
        authentication: LocalAuthentication(),
        privacy: AppPrivacy(),
      );
      final history = HistoryRepository(HistoryStore(database), log: log);
      final support = await getApplicationSupportDirectory();
      final local = ImportedComicsRepository(
        LocalComicsStore(database),
        Directory(p.join(support.path, 'local_comics')),
        history: history,
        log: log,
      );
      await local.initialize();
      final sourceWebView = SourceWebViewNavigation();
      final content = ComicContentRepository(ComicSnapshotsStore(database));
      sources = SourceRepository(
        SourceRegistry(
          SourcesStore(database),
          secrets: SecureSourceSecrets(),
          content: content,
        ),
        Directory(p.join(support.path, 'sources')),
        comicContent: content,
        runtimeFactory: JsfSourceRuntime.start,
        interact: sourceWebView.open,
        composeImage: SourceImageHost().call,
        log: log,
      );
      await sources.initialize();
      comicCache = ComicCache(
        directory: Directory(p.join(support.path, 'comic_cache')),
        log: log,
      );
      await comicCache.initialize();
      downloads = DownloadRepository(
        DownloadQueue(DownloadsStore(database), preferences: preferences),
        Directory(p.join(support.path, 'downloads')),
        sources: sources,
        log: log,
      );
      await downloads.initialize();
      final readerSettings = await ReaderPreferences.load(
        store: preferences,
        log: log,
      );
      final themeSettings = await ThemePreferences.load(
        store: preferences,
        log: log,
      );
      final homeSettings = await HomePreferences.load(
        store: preferences,
        log: log,
      );
      final comicCardSettings = await ComicCardPreferences.load(
        store: preferences,
        log: log,
      );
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
        appLock,
        readerSettings,
        themeSettings,
        homeSettings,
        comicCardSettings,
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
      appLock?.dispose();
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
    appLock.dispose();
    await appLock.saved;
    await comicCache.close();
    await tagTranslation.close();
    readerSettings.dispose();
    await readerSettings.saved;
    themeSettings.dispose();
    await themeSettings.saved;
    homeSettings.dispose();
    await homeSettings.saved;
    comicCardSettings.dispose();
    await comicCardSettings.saved;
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
