import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database.dart';
import '../database/repositories/read_later.dart';
import '../models/read_later/read_later.dart';
import '../services/downloads/downloads.dart';
import '../models/history/history.dart';
import '../models/home/home.dart';
import '../models/favorites/favorites.dart';
import '../services/comics/comics.dart';
import '../models/reader/reader.dart';
import '../services/source/catalog.dart';
import '../models/theme/theme.dart';
import 'providers.dart';
import 'shell.dart';

ThemeData _buildTheme(ColorScheme colors) => ThemeData(
  colorScheme: colors,
  appBarTheme: AppBarThemeData(
    backgroundColor: colors.surfaceContainer,
    foregroundColor: colors.onSurface,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
  ),
);

class OhoApp extends StatefulWidget {
  const OhoApp({
    super.key,
    required this.readerSettings,
    this.themeSettings,
    this.homeSettings,
    this.localComics,
    this.history,
    this.favorites,
    this.database,
    this.sources,
    this.downloads,
  });

  final ReaderSettingsModel readerSettings;
  final ThemeSettingsModel? themeSettings;
  final HomeSettingsModel? homeSettings;
  final LocalComicsService? localComics;
  final History? history;
  final Favorites? favorites;
  final AppDatabase? database;
  final SourceService? sources;
  final DownloadService? downloads;

  @override
  State<OhoApp> createState() => _OhoAppState();
}

class _OhoAppState extends State<OhoApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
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
  void dispose() {
    widget.readerSettings.removeListener(_showSettingsError);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        readerSettingsModelProvider.overrideWithValue(widget.readerSettings),
        if (widget.themeSettings case final settings?)
          themeSettingsModelProvider.overrideWithValue(settings),
        if (widget.homeSettings case final settings?)
          homeSettingsModelProvider.overrideWithValue(settings),
        localCatalogProvider.overrideWithValue(widget.localComics),
        historyProvider.overrideWithValue(
          widget.history ?? widget.localComics?.history,
        ),
        favoritesProvider.overrideWithValue(widget.favorites),
        readLaterProvider.overrideWith((ref) {
          final database = widget.database;
          return database == null
              ? null
              : ReadLater(ReadLaterRepository(database));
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
          final settings = ref.watch(themeSettingsModelProvider);
          return ListenableBuilder(
            listenable: settings,
            builder: (context, _) => DynamicColorBuilder(
              builder: (lightDynamic, darkDynamic) => MaterialApp(
                debugShowCheckedModeBanner: false,
                scaffoldMessengerKey: _messenger,
                themeMode: ThemeMode.values.byName(settings.mode.name),
                theme: _buildTheme(
                  (settings.palette == ThemePalette.dynamicColors
                          ? lightDynamic
                          : null) ??
                      ColorScheme.fromSeed(
                        seedColor: Color(
                          settings.palette.seed ?? ThemePalette.pink.seed!,
                        ),
                      ),
                ),
                darkTheme: _buildTheme(
                  (settings.palette == ThemePalette.dynamicColors
                          ? darkDynamic
                          : null) ??
                      ColorScheme.fromSeed(
                        seedColor: Color(
                          settings.palette.seed ?? ThemePalette.pink.seed!,
                        ),
                        brightness: Brightness.dark,
                      ),
                ),
                home: const AppShell(),
              ),
            ),
          );
        },
      ),
    );
  }
}
