import 'package:oho/data/stores/preferences_store.dart';

/// Persist the daily claim before networking, including unsuccessful batches.
class FollowingPreferences {
  FollowingPreferences(this._store);
  final PreferencesStore _store;
  static const enabledKey = 'following.autoCheck';
  static const dayKey = 'following.lastAutomaticDay';

  Future<void> get saved => _store.flush();

  Future<bool> get enabled async =>
      await _store.get(PrefKeys.followingAutoCheck) ?? false;

  Future<void> setEnabled(bool value) =>
      _store.set(PrefKeys.followingAutoCheck, value);

  Future<bool> claimDay(DateTime now) => _store.runAtomic((tx) async {
    if (!(await tx.get(PrefKeys.followingAutoCheck) ?? false)) return false;
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).toIso8601String().substring(0, 10);
    if (await tx.get(PrefKeys.followingLastAutomaticDay) == day) return false;
    await tx.set(PrefKeys.followingLastAutomaticDay, day);
    return true;
  });
}
