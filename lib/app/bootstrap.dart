import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../database/app_database.dart';
import '../library/history/store.dart';
import '../library/favorites/store.dart';
import '../local/storage/store.dart';
import '../preferences/reader/preferences.dart';
import '../preferences/reader/store.dart';
import 'oho_app.dart';

/// Owns storage lifetime and prevents readers from seeing unloaded preferences.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  late Future<ReaderPreferences> _initialization;
  AppDatabase? _database;
  ReaderPreferences? _preferences;
  LocalComicStore? _localComics;
  HistoryStore? _history;
  FavoritesStore? _favorites;

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
  }

  Future<ReaderPreferences> _initialize() async {
    final database = AppDatabase();
    try {
      await database.open();
      final history = HistoryStore(database);
      LocalComicStore? localComics;
      if (!kIsWeb) {
        final support = await getApplicationSupportDirectory();
        localComics = LocalComicStore(
          database,
          Directory(p.join(support.path, 'local_comics')),
          history: history,
        );
        await localComics.initialize();
      }
      final preferences = await ReaderPreferences.load(ReaderSettingsStore());
      if (!mounted) {
        preferences.dispose();
        throw StateError('应用已关闭');
      }
      _database = database;
      _preferences = preferences;
      _localComics = localComics;
      _history = history;
      _favorites = FavoritesStore(database);
      return preferences;
    } catch (error, stack) {
      await database.close();
      debugPrint('存储初始化失败：$error\n$stack');
      rethrow;
    }
  }

  @override
  void dispose() {
    final preferences = _preferences;
    preferences?.dispose();
    unawaited(_close(preferences));
    super.dispose();
  }

  Future<void> _close(ReaderPreferences? preferences) async {
    await preferences?.saved;
    await _database?.close();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ReaderPreferences>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return OhoApp(
            preferences: snapshot.requireData,
            localComics: _localComics,
            history: _history,
            favorites: _favorites,
          );
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Center(
              child: snapshot.hasError
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('无法初始化本地存储，请检查浏览器或设备的存储权限'),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => setState(() {
                            _initialization = _initialize();
                          }),
                          child: const Text('重试'),
                        ),
                      ],
                    )
                  : const CircularProgressIndicator(),
            ),
          ),
        );
      },
    );
  }
}
