import 'package:oho/app/following_check_lifecycle.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/data/stores/following_store.dart';
import 'package:oho/ui/core/comics/actions.dart';
import 'package:oho/ui/navigation.dart';

import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/app/app_lock_gate.dart';
import 'package:oho/data/repositories/app_lock_repository.dart';
import 'package:oho/app/app_shell.dart';
import 'package:oho/app/diagnostics_observer.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/preferences/comic_card_preferences.dart';
import 'package:oho/data/preferences/home_preferences.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/preferences/theme_preferences.dart';
import 'package:oho/data/repositories/read_later_repository.dart';
import 'package:oho/data/repositories/remote_source_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/read_later_store.dart';
import 'package:oho/ui/app_theme.dart';

class OhoApp extends StatefulWidget {
  const OhoApp({
    super.key,
    required this.readerSettings,
    this.themeSettings,
    this.homeSettings,
    this.comicCardSettings,
    this.localComics,
    this.history,
    this.favorites,
    this.database,
    this.sources,
    this.remoteSources,
    this.downloads,
    this.navigatorKey,
    this.tagTranslation,
    this.comicCache,
    this.coverCache,
    this.log,
    this.appLock,
  });

  final AppLockRepository? appLock;
  final AppLog? log;
  final ComicCache? comicCache;
  final CoverCache? coverCache;
  final TagTranslationRepository? tagTranslation;
  final ReaderPreferences readerSettings;
  final ThemePreferences? themeSettings;
  final HomePreferences? homeSettings;
  final ComicCardPreferences? comicCardSettings;
  final ImportedComicsRepository? localComics;
  final HistoryRepository? history;
  final FavoritesRepository? favorites;
  final AppDatabase? database;
  final SourceRepository? sources;
  final RemoteSourceRepository? remoteSources;
  final DownloadRepository? downloads;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<OhoApp> createState() => _OhoAppState();
}

class _OhoAppState extends State<OhoApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.readerSettings.addListener(_showSettingsError);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showSettingsError());
  }

  @override
  void didUpdateWidget(OhoApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.readerSettings != widget.readerSettings) {
      oldWidget.readerSettings.removeListener(_showSettingsError);
      widget.readerSettings.addListener(_showSettingsError);
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSettingsError());
    }
  }

  void _showSettingsError() {
    if (!mounted) return;
    final message = widget.readerSettings.errorMessage;
    if (message == null) return;
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.tagTranslation?.checkForUpdates());
    } else if (state == AppLifecycleState.paused) {
      unawaited(widget.comicCache?.flush());
      unawaited(widget.coverCache?.flush());
      unawaited(widget.log?.flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.readerSettings.removeListener(_showSettingsError);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      observers: [if (widget.log case final log?) DiagnosticsObserver(log)],
      overrides: [
        if (widget.log case final log?) appLogProvider.overrideWithValue(log),
        openComicItemProvider.overrideWithValue(openComicItem),
        appLockProvider.overrideWithValue(widget.appLock),
        if (widget.comicCache case final cache?)
          comicCacheProvider.overrideWithValue(cache),
        if (widget.coverCache case final cache?)
          coverCacheProvider.overrideWithValue(cache),
        tagTranslationProvider.overrideWithValue(widget.tagTranslation),
        readerPreferencesProvider.overrideWithValue(widget.readerSettings),
        if (widget.themeSettings case final settings?)
          themePreferencesProvider.overrideWithValue(settings),
        if (widget.homeSettings case final settings?)
          homePreferencesProvider.overrideWithValue(settings),
        if (widget.comicCardSettings case final settings?)
          comicCardPreferencesProvider.overrideWithValue(settings),
        importedComicsRepositoryProvider.overrideWithValue(widget.localComics),
        historyRepositoryProvider.overrideWithValue(
          widget.history ?? widget.localComics?.history,
        ),
        favoritesRepositoryProvider.overrideWithValue(widget.favorites),
        followingRepositoryProvider.overrideWith((ref) {
          final database = widget.database;
          return database == null
              ? null
              : FollowingRepository(FollowingStore(database));
        }),
        readLaterRepositoryProvider.overrideWith((ref) {
          final database = widget.database;
          return database == null
              ? null
              : ReadLaterRepository(ReadLaterStore(database));
        }),
        sourceRepositoryProvider.overrideWithValue(widget.sources),
        remoteSourceRepositoryProvider.overrideWithValue(widget.remoteSources),
        downloadRepositoryProvider.overrideWithValue(widget.downloads),
        databaseProvider.overrideWith(
          (ref) =>
              widget.database ??
              (throw StateError('Database has not been initialized')),
        ),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          final settings = ref.watch(themePreferencesProvider);
          return DynamicColorBuilder(
            builder: (lightDynamic, darkDynamic) => AppColorSchemes(
              lightDynamic: lightDynamic,
              darkDynamic: darkDynamic,
              child: ListenableBuilder(
                listenable: settings,
                builder: (context, _) {
                  final schemes = AppColorSchemes.of(context);
                  return MaterialApp(
                    debugShowCheckedModeBanner: false,
                    scrollBehavior: const AppScrollBehavior(),
                    scaffoldMessengerKey: _messenger,
                    navigatorKey: widget.navigatorKey,
                    themeMode: ThemeMode.values.byName(settings.mode.name),
                    theme: buildAppTheme(
                      schemes.resolve(settings.palette, Brightness.light),
                    ),
                    darkTheme: buildAppTheme(
                      schemes.resolve(settings.palette, Brightness.dark),
                    ),
                    builder: widget.appLock == null
                        ? null
                        : (context, child) =>
                              AppLockGate(lock: widget.appLock!, child: child!),
                    home: const FollowingCheckLifecycle(child: AppShell()),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
