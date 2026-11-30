import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/backup_coordinator.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/preferences_store.dart';

import '../../helpers/memory_preferences.dart';

void main() {
  late AppDatabase database;
  late MemoryPreferences preferences;
  late FavoritesStore favorites;
  late BackupRepository repository;
  late BackupInspection backup;
  late BackupCoordinator coordinator;
  late List<String> events;
  Object? reloadError;
  Object? displaysError;
  Completer<void>? saves;

  setUp(() async {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    preferences = MemoryPreferences();
    favorites = FavoritesStore(database);
    repository = BackupRepository(BackupStore(database), preferences);
    await favorites.createList('Saved');
    await preferences.setBool('downloads.wifiOnly', true);
    backup = await repository.inspect(
      Stream.value(
        await repository.export(BackupKind.app, password: 'test-password'),
      ),
      password: 'test-password',
    );
    await favorites.createList('Unsaved');
    await preferences.setBool('downloads.wifiOnly', false);
    events = [];
    reloadError = null;
    displaysError = null;
    saves = null;
    final unsubscribe = preferences.subscribe(
      const {PrefKeys.downloadsWifiOnly},
      () async {
        events.add('reload');
        expect(await preferences.get(PrefKeys.downloadsWifiOnly), isTrue);
        if (reloadError != null) throw reloadError!;
      },
    );
    addTearDown(unsubscribe);
    coordinator = BackupCoordinator(
      repository,
      waitForPendingSaves: () async => await saves?.future,
      restoreSourceDisplays: () async {
        events.add('displays');
        // Refresh must observe committed data, not run before replacement.
        expect((await favorites.load()).lists.map((list) => list.name), [
          'Saved',
        ]);
        if (displaysError != null) throw displaysError!;
      },
      invalidateAfterRestore: () => events.add('invalidate'),
    );
  });

  test(
    'export waits for pending saves and includes their actual values',
    () async {
      saves = Completer<void>();
      var completed = false;
      final export = coordinator
          .export(BackupKind.app, password: 'test-password')
          .then((bytes) {
            completed = true;
            return bytes;
          });
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);
      await preferences.setBool('downloads.wifiOnly', true);
      saves!.complete();
      final exported = await repository.inspect(
        Stream.value(await export),
        password: 'test-password',
      );
      await preferences.setBool('downloads.wifiOnly', false);
      await repository.restore(exported, replace: true);
      expect(await preferences.getBool('downloads.wifiOnly'), isTrue);
    },
  );

  test('replacement commits before refreshing live state', () async {
    final result = await coordinator.restore(backup, replace: true);
    expect(result.refreshErrors, isEmpty);
    expect(events, ['reload', 'displays', 'invalidate']);
  });

  test(
    'post-commit failures are reported without blocking independent refreshes',
    () async {
      displaysError = StateError('display refresh failed');
      reloadError = StateError('settings refresh failed');
      final result = await coordinator.restore(backup, replace: true);
      expect(result.refreshErrors, [same(displaysError), same(reloadError)]);
      expect(events, ['reload', 'displays', 'invalidate']);
      expect((await favorites.load()).lists.map((list) => list.name), [
        'Saved',
      ]);
    },
  );

  test('merge reports refresh failure without replacing settings', () async {
    final favoritesBackup = await repository.inspect(
      Stream.value(await repository.export(BackupKind.favorites)),
    );
    displaysError = StateError('display refresh failed');
    // This merge keeps both lists, unlike the replacement fixture.
    coordinator = BackupCoordinator(
      repository,
      waitForPendingSaves: () async {},
      restoreSourceDisplays: () async => throw displaysError!,
      invalidateAfterRestore: () =>
          fail('Merge must not invalidate preferences'),
    );
    final result = await coordinator.restore(favoritesBackup, replace: false);
    expect(result.refreshErrors, [same(displaysError)]);
    expect(events, isEmpty);
    expect(await preferences.getBool('downloads.wifiOnly'), isFalse);
    expect((await favorites.load()).lists, hasLength(2));
  });

  test(
    'failed database restore rolls back data and settings and can be retried',
    () async {
      await database.customStatement(
        "CREATE TRIGGER reject_restore BEFORE INSERT ON favorite_lists "
        "BEGIN SELECT RAISE(ABORT, 'Storage unavailable'); END",
      );
      await expectLater(
        coordinator.restore(backup, replace: true),
        throwsA(isA<Exception>()),
      );
      expect(events, isEmpty);
      expect(await preferences.getBool('downloads.wifiOnly'), isFalse);
      expect((await favorites.load()).lists.map((list) => list.name), [
        'Saved',
        'Unsaved',
      ]);
      await database.customStatement('DROP TRIGGER reject_restore');
      expect(
        (await coordinator.restore(backup, replace: true)).refreshErrors,
        isEmpty,
      );
    },
  );
}
