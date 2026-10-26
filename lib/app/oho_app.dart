import 'package:flutter/material.dart';

import '../library/history/store.dart';
import '../library/favorites/store.dart';
import '../local/storage/store.dart';
import '../preferences/reader/preferences.dart';
import 'app_shell.dart';

class OhoApp extends StatefulWidget {
  const OhoApp({
    super.key,
    required this.preferences,
    this.localComics,
    this.history,
    this.favorites,
  });

  final ReaderPreferences preferences;
  final LocalComicStore? localComics;
  final HistoryStore? history;
  final FavoritesStore? favorites;

  @override
  State<OhoApp> createState() => _OhoAppState();
}

class _OhoAppState extends State<OhoApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    widget.preferences.addListener(_showSettingsError);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showSettingsError());
  }

  @override
  void didUpdateWidget(OhoApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preferences != widget.preferences) {
      oldWidget.preferences.removeListener(_showSettingsError);
      widget.preferences.addListener(_showSettingsError);
      WidgetsBinding.instance.addPostFrameCallback((_) => _showSettingsError());
    }
  }

  void _showSettingsError() {
    if (!mounted) return;
    final message = widget.preferences.errorMessage;
    if (message == null) return;
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    widget.preferences.removeListener(_showSettingsError);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      home: AppShell(
        preferences: widget.preferences,
        localComics: widget.localComics,
        history: widget.history,
        favorites: widget.favorites,
      ),
    );
  }
}
