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
    log.record(
      LogLevel.error,
      'app',
      'flutter_error',
      error: details.exception,
      stack: details.stack,
    );
    previousFlutterError?.call(details);
  };
  final previousPlatformError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    log.record(
      LogLevel.error,
      'app',
      'unhandled_error',
      error: error,
      stack: stack,
    );
    return previousPlatformError?.call(error, stack) ?? false;
  };
  log.record(LogLevel.info, 'app', 'starting');
  unawaited(log.start());
  runApp(AppBootstrap(log: log));
}
