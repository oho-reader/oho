import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/tag_translation/tag_translation.dart';
import '../services/tag_translation/tag_translation.dart';
import '../database/database.dart';
import '../database/repositories/downloads.dart';
import '../database/repositories/favorites.dart';
import '../database/repositories/history.dart';
import '../database/repositories/local.dart';
import '../database/repositories/sources.dart';
import '../database/repositories/preferences.dart';
import '../database/repositories/source_secrets.dart';
import '../services/downloads/downloads.dart';
import '../models/favorites/favorites.dart';
import '../models/history/history.dart';
import '../models/home/home.dart';
import '../services/comics/comics.dart';
import '../services/comics/cache.dart';
import '../models/reader/reader.dart';
import '../services/source/catalog.dart';
import '../services/source/jsf_runtime.dart';
import '../services/source/image.dart';
import '../models/theme/theme.dart';
import '../ui/sources/source_webview_page.dart';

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
  final TagTranslationModel tagTranslation;
  final AppDatabase database;
  final ReaderSettingsModel readerSettings;
  final ThemeSettingsModel themeSettings;
  final HomeSettingsModel homeSettings;
  final LocalComicsService? localComics;
  final History history;
  final Favorites favorites;
  final SourceService sources;
  final DownloadService downloads;
  final SourceWebViewNavigation sourceWebView;
  Future<void>? _closing;

  static Future<AppDependencies> load() async {
    final database = AppDatabase();
    SourceService? sources;
    DownloadService? downloads;
    TagTranslationModel? tagTranslation;
    ComicCache? comicCache;
    try {
      await database.open();
      final preferences = PreferencesRepository();
      final history = History(HistoryRepository(database));
      final support = await getApplicationSupportDirectory();
      final local = LocalComicsService(
        LocalComicsModel(LocalCatalogRepository(database), history: history),
        Directory(p.join(support.path, 'local_comics')),
      );
      await local.initialize();
      final sourceWebView = SourceWebViewNavigation();
      sources = SourceService(
        SourcesModel(
          SourcesRepository(database),
          secrets: SecureSourceSecrets(),
        ),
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
      final downloadContent = ComicsService(sources: sources);
      downloads = DownloadService(
        DownloadsModel(DownloadsRepository(database), preferences: preferences),
        Directory(p.join(support.path, 'downloads')),
        loadChapter: downloadContent.chapter,
        loadCover: downloadContent.thumbnail,
      );
      await downloads.initialize();
      final readerSettings = await ReaderSettingsModel.load(preferences);
      final themeSettings = await ThemeSettingsModel.load(preferences);
      final homeSettings = await HomeSettingsModel.load(preferences);
      tagTranslation = TagTranslationModel(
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
        Favorites(FavoritesRepository(database)),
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
