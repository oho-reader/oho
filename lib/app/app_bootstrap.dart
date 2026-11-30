import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/app/app_dependencies.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/app_privacy.dart';
import 'package:oho/ui/settings/diagnostics_page.dart';

/// Gates the UI until application dependencies have finished loading.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key, required this.log});

  /// Ownership is transferred by main; kept alive across bootstrap retries.
  final AppLog log;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap>
    with WidgetsBindingObserver {
  late Future<AppDependencies> _initialization;
  AppDependencies? _dependencies;
  bool _canExportLogs = false;

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
    WidgetsBinding.instance.addObserver(this);
    _revealBootstrap();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _revealBootstrap();
  }

  void _revealBootstrap() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          _dependencies != null ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      // Loading and initialization errors contain no private content. They must
      // remain usable even if the app was backgrounded before startup finished.
      try {
        await AppPrivacy().reveal();
      } catch (error, stack) {
        widget.log.record(
          LogLevel.warning,
          'app',
          'privacy_reveal_failed',
          error: error,
          stack: stack,
        );
      }
    });
  }

  Future<AppDependencies> _initialize() =>
      widget.log.run('app', 'initialize', _performInitialize);

  Future<AppDependencies> _performInitialize() async {
    try {
      // Diagnostics may include private data. A failed startup must not expose
      // log export when the device-local lock is enabled or cannot be read.
      _canExportLogs = false;
      final lockEnabled = await AppPrivacy().isEnabled();
      if (mounted) setState(() => _canExportLogs = !lockEnabled);
      final dependencies = await AppDependencies.load(log: widget.log);
      if (!mounted) {
        await dependencies.close();
        throw StateError('应用已关闭');
      }
      return _dependencies = dependencies;
    } catch (error, stack) {
      widget.log.record(
        LogLevel.error,
        'app',
        'initialization_failed',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final dependencies = _dependencies;
    unawaited(_close(dependencies));
    super.dispose();
  }

  Future<void> _close(AppDependencies? dependencies) async {
    try {
      await dependencies?.close();
    } catch (error, stack) {
      widget.log.record(
        LogLevel.error,
        'app',
        'shutdown_failed',
        error: error,
        stack: stack,
      );
    } finally {
      await widget.log.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppDependencies>(
    future: _initialization,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        final dependencies = snapshot.requireData;
        return OhoApp(
          log: widget.log,
          appLock: dependencies.appLock,
          database: dependencies.database,
          comicCache: dependencies.comicCache,
          coverCache: dependencies.coverCache,
          tagTranslation: dependencies.tagTranslation,
          readerSettings: dependencies.readerSettings,
          themeSettings: dependencies.themeSettings,
          homeSettings: dependencies.homeSettings,
          comicCardSettings: dependencies.comicCardSettings,
          localComics: dependencies.localComics,
          history: dependencies.history,
          favorites: dependencies.favorites,
          sources: dependencies.sources,
          downloads: dependencies.downloads,
          navigatorKey: dependencies.sourceWebView.navigatorKey,
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.light,
          scaffoldBackgroundColor: const Color(0xFFFFFFFF),
        ),
        darkTheme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF121212),
        ),
        home: Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('无法初始化应用，请检查设备的存储空间或重试'),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => setState(() {
                          _initialization = _initialize();
                        }),
                        child: const Text('重试'),
                      ),
                      if (_canExportLogs) ExportLogsButton(log: widget.log),
                    ],
                  )
                : Image.asset(
                    'assets/images/logo.png',
                    width: 144,
                    height: 144,
                    excludeFromSemantics: true,
                  ),
          ),
        ),
      );
    },
  );
}
