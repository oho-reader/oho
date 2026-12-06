import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/preferences/favorite_preferences.dart';
import 'package:oho/data/preferences/image_favorites_preferences.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/settings.dart';

import '../../helpers/memory_preferences.dart';

void main() {
  test('failed writes throw to caller without poisoning subsequent writes or flush', () async {
    var fail = true;
    final store = MemoryPreferences(
      onOperation: (op, _) async {
        if (fail && op == 'set') throw StateError('disk full');
      },
    );

    await expectLater(
      store.set(PrefKeys.downloadsWifiOnly, false),
      throwsStateError,
    );
    fail = false;
    await store.set(PrefKeys.downloadsWifiOnly, true);
    await store.flush();
    expect(await store.get(PrefKeys.downloadsWifiOnly), isTrue);
  });

  test(
    'runAtomic executes read-modify-write atomically and guards escaped tx',
    () async {
      final store = MemoryPreferences();
      late PreferenceTx escaped;
      await store.set(PrefKeys.followingAutoCheck, true);

      final claimed = await store.runAtomic((tx) async {
        escaped = tx;
        if (await tx.get(PrefKeys.followingAutoCheck) != true) return false;
        await tx.set(PrefKeys.followingLastAutomaticDay, '2026-11-29');
        return true;
      });

      expect(claimed, isTrue);
      expect(await store.get(PrefKeys.followingLastAutomaticDay), '2026-11-29');
      expect(() => escaped.get(PrefKeys.followingAutoCheck), throwsStateError);
    },
  );

  test('restoreBackup releases queue before notifying and isolates subscriber errors', () async {
    final store = MemoryPreferences();
    final events = <String>[];
    final failure = StateError('broken subscriber');

    final unsub1 = store.subscribe(
      const {PrefKeys.downloadsWifiOnly},
      () async {
        // Must be able to read from store without deadlocking.
        final value = await store.get(PrefKeys.downloadsWifiOnly);
        events.add('sub1:$value');
        throw failure;
      },
    );
    final unsub2 = store.subscribe(
      const {PrefKeys.downloadsWifiOnly},
      () async {
        final value = await store.get(PrefKeys.downloadsWifiOnly);
        events.add('sub2:$value');
      },
    );
    addTearDown(() {
      unsub1();
      unsub2();
    });

    final errors = await store.restoreBackup({'downloads.wifiOnly': false});

    expect(errors, [same(failure)]);
    expect(events, ['sub1:false', 'sub2:false']);
  });

  test('backup schema includes image_favorites.masonry and validates favorites.open_action as enum string', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final store = MemoryPreferences();
    final repository = BackupRepository(BackupStore(database), store);

    final imagePrefs = ImageFavoritesPreferences(store);
    await imagePrefs.setMasonry(true);
    final favoritePrefs = await FavoritePreferences.load(store);
    addTearDown(favoritePrefs.dispose);
    await favoritePrefs.setOpenAction(FavoriteOpenAction.offline);

    final bytes = await repository.export(
      BackupKind.app,
      password: 'secret-password',
    );
    final inspection = await repository.inspect(
      Stream.value(bytes),
      password: 'secret-password',
    );

    await imagePrefs.setMasonry(false);
    await favoritePrefs.setOpenAction(FavoriteOpenAction.menu);

    final refreshErrors = await repository.restore(inspection, replace: true);
    expect(refreshErrors, isEmpty);
    expect(await imagePrefs.loadMasonry(), isTrue);
    expect(favoritePrefs.openAction, FavoriteOpenAction.offline);

    expect(
      () =>
          store.validateBackup({'favorites.open_action': 'not_a_real_action'}),
      throwsFormatException,
    );
  });

  test(
    'normalizes untyped string lists returned by platform getAll backends',
    () async {
      final backend = _UntypedListBackend({
        PrefKeys.exploreOrder.name: <dynamic>['b', 'a'],
        PrefKeys.categoryOrder.name: <Object?>['cat2', 'cat1'],
        PrefKeys.exploreDisabled.name: <dynamic>[],
        PrefKeys.categoryDisabled.name: <Object?>['bad', 123],
      });
      final store = PreferencesStore.withBackend(backend);

      expect(await store.get(PrefKeys.exploreOrder), ['b', 'a']);
      expect(await store.get(PrefKeys.categoryOrder), ['cat2', 'cat1']);
      expect(await store.get(PrefKeys.exploreDisabled), isEmpty);
      expect(await store.get(PrefKeys.categoryDisabled), isNull);
      expect(await store.getStringList(PrefKeys.exploreOrder.name), ['b', 'a']);

      final all = await store.getAll(
        allowList: {
          PrefKeys.exploreOrder.name,
          PrefKeys.categoryOrder.name,
          PrefKeys.exploreDisabled.name,
        },
      );
      expect(all[PrefKeys.exploreOrder.name], isA<List<String>>());
      expect(all[PrefKeys.categoryOrder.name], isA<List<String>>());
      expect(all[PrefKeys.exploreDisabled.name], isA<List<String>>());
    },
  );
}

class _UntypedListBackend implements PreferencesBackend {
  _UntypedListBackend(this._data);
  final Map<String, Object?> _data;

  @override
  Future<Map<String, Object?>> getAll(Set<String> keys) async => {
    for (final key in keys)
      if (_data.containsKey(key)) key: _data[key],
  };

  @override
  Future<void> set(String key, Object? value) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }
}
