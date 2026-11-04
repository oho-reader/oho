import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/app/dependencies.dart';
import 'package:oho/app/app.dart';

/// Gates the UI until application dependencies have finished loading.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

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
      final dependencies = await AppDependencies.load();
      if (!mounted) {
        await dependencies.close();
        throw StateError('应用已关闭');
      }
      return _dependencies = dependencies;
    } catch (error, stack) {
      debugPrint('存储初始化失败：$error\n$stack');
      rethrow;
    }
  }

  @override
  void dispose() {
    final dependencies = _dependencies;
    if (dependencies != null) unawaited(dependencies.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppDependencies>(
    future: _initialization,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        final dependencies = snapshot.requireData;
        return OhoApp(
          database: dependencies.database,
          comicCache: dependencies.comicCache,
          tagTranslation: dependencies.tagTranslation,
          readerSettings: dependencies.readerSettings,
          themeSettings: dependencies.themeSettings,
          homeSettings: dependencies.homeSettings,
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
                      const Text('无法初始化本地存储，请检查设备的存储权限'),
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
