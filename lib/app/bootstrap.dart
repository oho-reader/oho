import 'dart:async';

import 'package:flutter/material.dart';

import '../database/app_database.dart';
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

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
  }

  Future<ReaderPreferences> _initialize() async {
    final database = AppDatabase();
    try {
      await database.open();
      final preferences = await ReaderPreferences.load(ReaderSettingsStore());
      if (!mounted) {
        preferences.dispose();
        throw StateError('应用已关闭');
      }
      _database = database;
      _preferences = preferences;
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
        if (snapshot.hasData) return OhoApp(preferences: snapshot.requireData);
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
