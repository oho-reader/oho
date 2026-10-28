import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database.dart';
import '../database/repositories/read_later.dart';
import '../models/read_later.dart';
import '../models/downloads.dart';
import '../models/history.dart';
import '../models/favorites.dart';
import '../models/comics.dart';
import '../models/reader.dart';
import '../models/sources.dart';
import 'providers.dart';
import 'shell.dart';

class OhoApp extends StatefulWidget {
  const OhoApp({
    super.key,
    required this.readerSettings,
    this.localComics,
    this.history,
    this.favorites,
    this.database,
    this.sources,
    this.downloads,
  });

  final ReaderSettingsModel readerSettings;
  final LocalCatalog? localComics;
  final History? history;
  final Favorites? favorites;
  final AppDatabase? database;
  final SourceCatalog? sources;
  final Downloads? downloads;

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
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: _messenger,
        home: const AppShell(),
      ),
    );
  }
}
