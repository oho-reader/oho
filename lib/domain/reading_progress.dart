import 'dart:async';

import 'package:oho/domain/reader.dart';

/// Serializes one chapter's reported positions independently of widget lifetime.
class ReadingProgressWriter {
  ReadingProgressWriter({required this._save, this._onError});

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
      unawaited(flush());
    } else {
      _timer = Timer(const Duration(milliseconds: 300), flush);
    }
  }

  /// Drains the latest position and queued writes; repeated flushes are harmless.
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
          // Retry only the latest position on a later flush, never stale writes
          // or an unbounded background retry loop.
          if (identical(position, _lastPosition)) {
            _pendingPosition ??= position;
          }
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
