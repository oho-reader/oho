import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/preferences/favorite_preferences.dart';
import 'package:oho/domain/settings.dart';

import '../helpers/memory_preferences.dart';

class _FailingPreferences {
  _FailingPreferences() : store = MemoryPreferences() {
    store.backend.onOperation = (op, _) async {
      if (fail && op == 'set') throw StateError('Unavailable');
    };
  }

  final MemoryPreferences store;
  bool fail = true;
}

void main() {
  test('missing and unknown values default to the menu', () async {
    final store = MemoryPreferences();
    for (final value in [null, 'unknown']) {
      if (value != null) store.strings[FavoritePreferences.storageKey] = value;
      final preferences = await FavoritePreferences.load(store);
      expect(preferences.openAction, FavoriteOpenAction.menu);
      preferences.dispose();
    }
  });

  test('all actions persist and reload', () async {
    final store = MemoryPreferences();
    final preferences = await FavoritePreferences.load(store);
    addTearDown(preferences.dispose);
    for (final action in FavoriteOpenAction.values) {
      await preferences.setOpenAction(action);
      final restored = await FavoritePreferences.load(store);
      expect(restored.openAction, action);
      restored.dispose();
    }
  });

  test('rapid changes are saved in order', () async {
    final store = MemoryPreferences();
    final preferences = await FavoritePreferences.load(store);
    addTearDown(preferences.dispose);
    preferences.setOpenAction(FavoriteOpenAction.read);
    preferences.setOpenAction(FavoriteOpenAction.offline);
    await preferences.saved;
    expect(store.strings[FavoritePreferences.storageKey], 'offline');
  });

  test('failed writes report an error and later writes recover', () async {
    final harness = _FailingPreferences();
    final store = harness.store;
    final preferences = await FavoritePreferences.load(store);
    addTearDown(preferences.dispose);
    await preferences.setOpenAction(FavoriteOpenAction.read);
    expect(preferences.errorMessage, isNotNull);
    harness.fail = false;
    await preferences.setOpenAction(FavoriteOpenAction.offline);
    expect(preferences.errorMessage, isNull);
    expect(store.strings[FavoritePreferences.storageKey], 'offline');
  });
}
