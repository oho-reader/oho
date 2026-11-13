import 'dart:async';

/// Releases application-owned resources in reverse construction order.
/// Every cleanup runs, even when an earlier cleanup fails.
class AppResources {
  final _cleanup = <FutureOr<void> Function()>[];
  Future<void>? _closing;

  void own(FutureOr<void> Function() cleanup) {
    if (_closing != null) throw StateError('Application resources are closing');
    _cleanup.add(cleanup);
  }

  Future<void> close() => _closing ??= Future<void>.microtask(_close);

  Future<void> _close() async {
    Object? firstError;
    StackTrace? firstStack;
    for (final cleanup in _cleanup.reversed) {
      try {
        await cleanup();
      } catch (error, stack) {
        firstError ??= error;
        firstStack ??= stack;
      }
    }
    _cleanup.clear();
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }
}
