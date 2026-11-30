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
}
