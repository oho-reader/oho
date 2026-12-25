import 'dart:async';
import 'dart:io';

import 'package:local_auth/local_auth.dart';
import 'package:oho/app/app_resources.dart';
import 'package:oho/data/preferences/comic_card_preferences.dart';
import 'package:oho/data/preferences/home_preferences.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/preferences/theme_preferences.dart';
import 'package:oho/data/repositories/app_lock_repository.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/repositories/remote_source_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/data/services/app_privacy.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/sources/runtime/images.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/services/tags/dictionary.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/stores/downloads_store.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/stores/imported_comics_store.dart';
import 'package:oho/data/stores/source_repositories_store.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/ui/sources/source_webview_navigation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The composition root owns loaded resources and the shared SQLite connection.
class AppDependencies {
  AppDependencies._(
    this._resources,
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
    this.remoteSources,
    this.downloads,
    this.sourceWebView,
    this.tagTranslation,
    this.comicCache,
    this.coverCache,
  );

  final AppResources _resources;
  final AppLockRepository appLock;
  final ComicCache comicCache;
  final CoverCache coverCache;
  final TagTranslationRepository tagTranslation;
  final AppDatabase database;
  final ReaderPreferences readerSettings;
  final ThemePreferences themeSettings;
  final HomePreferences homeSettings;
  final ComicCardPreferences comicCardSettings;
  final ImportedComicsRepository localComics;
  final HistoryRepository history;
  final FavoritesRepository favorites;
  final SourceRepository sources;
  final RemoteSourceRepository remoteSources;
  final DownloadRepository downloads;
  final SourceWebViewNavigation sourceWebView;

  static Future<AppDependencies> load({required AppLog log}) async {
    final resources = AppResources();
    final database = AppDatabase();
    resources.own(database.close);
    try {
      String appVersion;
      try {
        final info = await PackageInfo.fromPlatform();
        appVersion = '${info.version} (${info.buildNumber})';
      } catch (_) {
        appVersion = 'unavailable';
      }
      await database.open();
      final preferences = PreferencesStore.logged(log);
      final appLock = await AppLockRepository.load(
        authentication: LocalAuthentication(),
        privacy: AppPrivacy(),
      );
      resources.own(() async {
        appLock.dispose();
        await appLock.saved;
      });
      final history = HistoryRepository(HistoryStore(database), log: log);
      final support = await getApplicationSupportDirectory();
      final local = ImportedComicsRepository(
        ImportedComicsStore(database),
        Directory(p.join(support.path, 'local_comics')),
        history: history,
        log: log,
      );
      await local.initialize();
      final sourceWebView = SourceWebViewNavigation(log: log);
      final snapshots = ComicSnapshotRepository(ComicSnapshotsStore(database));
      final sources = SourceRepository(
        SourceRegistry(
          SourcesStore(database),
          secrets: SecureSourceSecrets(),
          snapshots: snapshots,
        ),
        Directory(p.join(support.path, 'sources')),
        runtimeFactory: JsfSourceRuntime.start,
        interact: sourceWebView.open,
        composeImage: SourceImageHost().call,
        log: log,
      );
      resources.own(sources.close);
      await sources.initialize();
      final remoteSources = RemoteSourceRepository(
        SourceRepositoriesStore(database),
        sources,
        log: log,
      );
      resources.own(remoteSources.close);
      await remoteSources.initialize();
      final comicCache = ComicCache(
        directory: Directory(p.join(support.path, 'comic_cache')),
        log: log,
      );
      resources.own(comicCache.close);
      await comicCache.initialize();
      final coverCache = CoverCache(
        directory: Directory(p.join(support.path, 'cover_cache')),
        log: log,
      );
      resources.own(coverCache.close);
      await coverCache.initialize();
      final downloads = DownloadRepository(
        DownloadsStore(database),
        Directory(p.join(support.path, 'downloads')),
        sources: sources,
        preferences: preferences,
        log: log,
      );
      resources.own(downloads.close);
      await downloads.initialize();
      final readerSettings = await ReaderPreferences.load(
        store: preferences,
        log: log,
      );
      resources.own(() async {
        readerSettings.dispose();
        await readerSettings.saved;
      });
      final themeSettings = await ThemePreferences.load(
        store: preferences,
        log: log,
      );
      resources.own(() async {
        themeSettings.dispose();
        await themeSettings.saved;
      });
      final homeSettings = await HomePreferences.load(
        store: preferences,
        log: log,
      );
      resources.own(() async {
        homeSettings.dispose();
        await homeSettings.saved;
      });
      final comicCardSettings = await ComicCardPreferences.load(
        store: preferences,
        log: log,
      );
      resources.own(() async {
        comicCardSettings.dispose();
        await comicCardSettings.saved;
      });
      final tagTranslation = TagTranslationRepository(
        preferences: preferences,
        cache: TranslationCache(
          Directory(p.join(support.path, 'tag_translation')),
        ),
        downloader: TranslationDownloader(GithubTranslationTransport()),
      );
      resources.own(tagTranslation.close);
      await tagTranslation.restore();
      unawaited(tagTranslation.ensureInitialized());
      log.info(
        'app',
        'App initialized',
        fields: {
          'version': appVersion,
          'os':
              '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
        },
      );
      return AppDependencies._(
        resources,
        database,
        appLock,
        readerSettings,
        themeSettings,
        homeSettings,
        comicCardSettings,
        local,
        history,
        FavoritesRepository(FavoritesStore(database), log: log),
        sources,
        remoteSources,
        downloads,
        sourceWebView,
        tagTranslation,
        comicCache,
        coverCache,
      );
    } catch (error, stack) {
      try {
        await resources.close();
      } catch (cleanupError, cleanupStack) {
        log.error(
          'app',
          'Startup cleanup failed',
          error: cleanupError,
          stack: cleanupStack,
        );
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> close() => _resources.close();
}
