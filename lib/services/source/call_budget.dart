import 'dart:async';

/// Counts execution/wait time, excluding explicit user interaction.
class SourceCallBudget {
  SourceCallBudget(this._remaining, this._onExpired, {bool paused = false}) {
    if (!paused) resume();
  }

  Duration _remaining;
  final void Function() _onExpired;
  final _elapsed = Stopwatch();
  Timer? _timer;
  bool _disposed = false;

  void pause() {
    if (_disposed || !_elapsed.isRunning) return;
    _elapsed.stop();
    _remaining -= _elapsed.elapsed;
    _elapsed.reset();
    _timer?.cancel();
  }

  void resume() {
    if (_disposed || _elapsed.isRunning) return;
    _elapsed.start();
    _timer = Timer(_remaining.isNegative ? Duration.zero : _remaining, () {
      dispose();
      _onExpired();
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _elapsed.stop();
  }
}
