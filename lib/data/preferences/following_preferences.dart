import 'package:oho/data/stores/preferences_store.dart';

/// Persist the daily claim before networking, including unsuccessful batches.
class FollowingPreferences {
  FollowingPreferences(this._store);
  final PreferencesStore _store;
  static const enabledKey = 'following.autoCheck';
  static const dayKey = 'following.lastAutomaticDay';

  Future<void> _pending = Future.value();
  Future<void> get saved => _pending;

  Future<T> _write<T>(Future<T> Function() operation) {
    final next = _pending.then((_) => operation());
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<bool> get enabled async {
    await saved;
    return await _store.getBool(enabledKey) ?? false;
  }

  Future<void> setEnabled(bool value) =>
      _write(() => _store.setBool(enabledKey, value));

  Future<bool> claimDay(DateTime now) => _write(() async {
    if (!(await _store.getBool(enabledKey) ?? false)) return false;
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).toIso8601String().substring(0, 10);
    if (await _store.getString(dayKey) == day) return false;
    await _store.setString(dayKey, day);
    return true;
  });
}
