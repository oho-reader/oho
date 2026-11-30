import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/app/app_bootstrap.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final log = AppLog();
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    log.error(
      'app',
      'Flutter error',
      error: details.exception,
      stack: details.stack,
      deduplicate: false,
    );
    previousFlutterError?.call(details);
  };
  final previousPlatformError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    log.error(
      'app',
      'Unhandled error',
      error: error,
      stack: stack,
      deduplicate: false,
    );
    return previousPlatformError?.call(error, stack) ?? false;
  };
  log.info('app', 'App starting');
  unawaited(log.start());
  runApp(AppBootstrap(log: log));
}
