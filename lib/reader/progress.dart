import 'dart:async';

import '../content/reading_position.dart';

/// One chapter's progress-saving protocol, independent of Flutter lifecycles.
/// Callers report displayed positions and flush on suspension, detachment or exit.
class ReadingProgress {
  ReadingProgress({required this._save, this._onError});

  final Future<void> Function(ReadingPosition) _save;
  final void Function(Object error)? _onError;
  bool _failed = false;
  ReadingPosition? _lastPosition;
  ReadingPosition? _pendingPosition;
  Timer? _timer;
  Future<void> _saved = Future.value();

  void report(ReadingPosition position) {
    final previous = _lastPosition;
    if (previous != null &&
        previous.pageIndex == position.pageIndex &&
        (previous.pageOffset - position.pageOffset).abs() < 0.0001 &&
        previous.completed == position.completed) {
      return;
    }
    _lastPosition = position;
    _pendingPosition = position;
    _timer?.cancel();
    if (previous == null) {
      flush();
    } else {
      _timer = Timer(const Duration(milliseconds: 300), flush);
    }
  }

  /// Queues the latest position immediately and waits for all queued writes.
  /// Repeated flushes never save the same pending position twice.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final position = _pendingPosition;
    _pendingPosition = null;
    if (position != null) {
      _saved = _saved.then((_) async {
        try {
          await _save(position);
          _failed = false;
        } catch (error) {
          if (!_failed) {
            _failed = true;
            _onError?.call(error);
          }
        }
      });
    }
    return _saved;
  }
}
