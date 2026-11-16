import 'package:flutter/foundation.dart';
import 'package:oho/data/preferences/following_preferences.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/domain/comic.dart';

/// Coordinates batches; ComicRepository also merges requests across other callers.
class FollowingCheckCoordinator extends ChangeNotifier {
  FollowingCheckCoordinator(
    this._following,
    this.preferences,
    this._refresh, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final FollowingRepository _following;
  final FollowingPreferences preferences;
  final Future<void> Function(ComicSummary) _refresh;
  final DateTime Function() _now;
  final _active = <String, Future<void>>{};
  final Map<String, Object> _errors = {};
  Map<String, Object> get errors => Map.unmodifiable(_errors);
  bool get checking => _active.isNotEmpty || _batch != null;
  bool checkingComic(ComicIdentity comic) => _active.containsKey(comic.key);
  Future<void>? _batch;
  Future<void>? _automatic;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> check(ComicSummary comic) {
    final current = _active[comic.identity.key];
    if (current != null) return current;
    final future = _check(comic);
    _active[comic.identity.key] = future;
    _changed();
    return future;
  }

  Future<void> _check(ComicSummary comic) async {
    // Yield so the active operation is registered before completion/notification.
    await Future<void>.value();
    _errors.remove(comic.identity.key);
    try {
      await _refresh(comic);
    } catch (error) {
      _errors[comic.identity.key] = error;
    } finally {
      _active.remove(comic.identity.key);
      _changed();
    }
  }

  Future<void> checkAll() => _batch ??= _checkAll();

  Future<void> _checkAll() async {
    await Future<void>.value();
    _changed();
    try {
      final entries = await _following.watch().first;
      for (final entry in entries) {
        if (_disposed) break;
        await check(entry.comic);
      }
    } finally {
      _batch = null;
      _changed();
    }
  }

  Future<void> checkAutomatically() => _automatic ??= _checkAutomatically();

  Future<void> _checkAutomatically() async {
    await Future<void>.value();
    try {
      if (await preferences.claimDay(_now()) && !_disposed) await checkAll();
    } finally {
      _automatic = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
