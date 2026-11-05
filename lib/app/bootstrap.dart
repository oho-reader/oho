import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/app/dependencies.dart';
import 'package:oho/app/app.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/settings/diagnostics.dart';

/// Gates the UI until application dependencies have finished loading.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key, required this.log});

  /// Ownership is transferred by main; kept alive across bootstrap retries.
  final AppLog log;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  late Future<AppDependencies> _initialization;
  AppDependencies? _dependencies;

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
  }

  Future<AppDependencies> _initialize() async {
    try {
      widget.log.record(LogLevel.info, 'app', 'initializing');
      final dependencies = await AppDependencies.load(log: widget.log);
      if (!mounted) {
        await dependencies.close();
        throw StateError('应用已关闭');
      }
      widget.log.record(LogLevel.info, 'app', 'initialized');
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
          database: dependencies.database,
          comicCache: dependencies.comicCache,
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
                      ExportLogsButton(log: widget.log),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    },
  );
}
