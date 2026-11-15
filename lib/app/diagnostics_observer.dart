import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/services/logging/log.dart';

/// Captures asynchronous read failures before a page renders its error state.
/// Provider values/arguments are deliberately never logged.
final class DiagnosticsObserver extends ProviderObserver {
  DiagnosticsObserver(this.log);
  final AppLog log;

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    log.failure(
      'state',
      'Load ${context.provider.name ?? 'application data'} failed',
      error,
      stackTrace,
    );
  }
}
