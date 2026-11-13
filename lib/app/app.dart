import 'package:oho/ui/core/comics/actions.dart';
import 'package:oho/ui/navigation.dart';

import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/app/app_lock.dart';
import 'package:oho/data/repositories/app_lock.dart';
import 'package:oho/app/shell.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/favorites.dart';
import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/repositories/preferences/comic_cards.dart';
import 'package:oho/data/repositories/preferences/home.dart';
import 'package:oho/data/repositories/preferences/reader.dart';
import 'package:oho/data/repositories/preferences/theme.dart';
import 'package:oho/data/repositories/read_later.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/repositories/tag_translation.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/database/database.dart';
import 'package:oho/data/services/database/read_later.dart';
import 'package:oho/ui/theme.dart';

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
    this.downloads,
    this.navigatorKey,
    this.tagTranslation,
    this.comicCache,
    this.log,
    this.appLock,
  });

  final AppLockRepository? appLock;
  final AppLog? log;
  final ComicCache? comicCache;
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
      overrides: [
        if (widget.log case final log?) appLogProvider.overrideWithValue(log),
        openComicItemProvider.overrideWithValue(openComicItem),
        appLockProvider.overrideWithValue(widget.appLock),
        if (widget.comicCache case final cache?)
          comicCacheProvider.overrideWithValue(cache),
        tagTranslationProvider.overrideWithValue(widget.tagTranslation),
        readerPreferencesProvider.overrideWithValue(widget.readerSettings),
        if (widget.themeSettings case final settings?)
          themePreferencesProvider.overrideWithValue(settings),
        if (widget.homeSettings case final settings?)
          homePreferencesProvider.overrideWithValue(settings),
        if (widget.comicCardSettings case final settings?)
          comicCardPreferencesProvider.overrideWithValue(settings),
        localCatalogProvider.overrideWithValue(widget.localComics),
        historyProvider.overrideWithValue(
          widget.history ?? widget.localComics?.history,
        ),
        favoritesProvider.overrideWithValue(widget.favorites),
        readLaterProvider.overrideWith((ref) {
          final database = widget.database;
          return database == null
              ? null
              : ReadLaterRepository(ReadLaterStore(database));
        }),
        sourceCatalogProvider.overrideWithValue(widget.sources),
        downloadsProvider.overrideWithValue(widget.downloads),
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
                    home: const AppShell(),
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
