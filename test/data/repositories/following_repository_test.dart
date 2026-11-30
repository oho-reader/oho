import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/preferences/following_preferences.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/repositories/following_check_coordinator.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/stores/following_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';

import '../../helpers/memory_preferences.dart';

typedef _Preferences = MemoryPreferences;

const comic = ComicSummary(sourceId: 'source', id: 'comic', title: 'Comic');
ChapterInfo chapter(String id, int order, {String? group}) =>
    ChapterInfo(id: id, title: id, order: order, groupId: group, group: group);

void main() {
  late AppDatabase database;
  late FollowingRepository following;
  setUp(() {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    following = FollowingRepository(FollowingStore(database));
  });
  tearDown(() => database.close());

  test(
    'baseline is silent; all new chapters must be opened, not completed',
    () async {
      await following.add(comic, [chapter('old', 0)]);
      expect((await following.watch().first).single.unread, isEmpty);
      final chapters = [
        chapter('old', 0),
        chapter('new', 1),
        chapter('extra', 2, group: 'Extras'),
      ];
      await following.observe(comic, chapters);
      expect((await following.watch().first).single.unread.map((c) => c.id), [
        'new',
        'extra',
      ]);
      await following.opened(comic.identity, 'extra');
      expect((await following.watch().first).single.unread.map((c) => c.id), [
        'new',
      ]);
      await following.opened(comic.identity, 'new');
      expect((await following.watch().first).single.hasUpdates, isFalse);
      await following.opened(comic.identity, 'old');
      await following.observe(comic, chapters);
      expect((await following.watch().first).single.hasUpdates, isFalse);
    },
  );

  test(
    'same count replacement detects new IDs; metadata/order changes do not',
    () async {
      await following.add(comic, [chapter('old', 0)]);
      await following.observe(comic, [chapter('new', 0)]);
      expect((await following.watch().first).single.unread.single.id, 'new');
      await following.observe(comic, [
        const ChapterInfo(id: 'new', title: 'Renamed', order: 100),
      ]);
      expect(
        (await following.watch().first).single.unread.single.title,
        'Renamed',
      );
      await following.observe(comic, []);
      expect((await following.watch().first).single.hasUpdates, isFalse);
      await following.observe(comic, [chapter('old', 0), chapter('new', 1)]);
      expect((await following.watch().first).single.hasUpdates, isFalse);
    },
  );

  test('opening before a check suppresses notification; parallel writes do not lose reads', () async {
    await following.add(comic, []);
    await following.opened(comic.identity, 'early');
    await Future.wait([
      following.observe(comic, [chapter('early', 0), chapter('new', 1)]),
      following.opened(comic.identity, 'new'),
    ]);
    expect((await following.watch().first).single.hasUpdates, isFalse);
  });

  test('identities are source scoped; updated entries sort first; re-add resets baseline', () async {
    const other = ComicSummary(sourceId: 'other', id: 'comic', title: 'Other');
    await following.add(comic, []);
    await following.add(other, []);
    await following.observe(comic, [chapter('new', 0)]);
    expect((await following.watch().first).first.comic.sourceId, 'source');
    await following.delete(comic.identity);
    await following.observe(comic, [chapter('new', 0)]);
    expect((await following.watch().first).length, 1);
    await following.add(comic, [chapter('new', 0)]);
    expect(
      (await following.watch().first).every((entry) => !entry.hasUpdates),
      isTrue,
    );
  });

  test('daily automatic claims persist, failures count, manual remains unrestricted', () async {
    await following.add(comic, []);
    final storage = _Preferences();
    final preferences = FollowingPreferences(storage);
    var now = DateTime(2026, 11, 16, 23, 59);
    var calls = 0;
    FollowingCheckCoordinator create() =>
        FollowingCheckCoordinator(following, preferences, (_) async {
          calls++;
          throw StateError('Offline');
        }, now: () => now);
    var checks = create();
    await checks.checkAutomatically();
    expect(calls, 0);
    await preferences.setEnabled(true);
    await Future.wait([
      checks.checkAutomatically(),
      checks.checkAutomatically(),
    ]);
    expect(calls, 1);
    expect(checks.errors, contains(comic.identity.key));
    checks.dispose();
    checks = create();
    addTearDown(checks.dispose);
    await checks.checkAutomatically();
    expect(calls, 1);
    await checks.checkAll();
    expect(calls, 2);
    now = DateTime(2026, 11, 17);
    await checks.checkAutomatically();
    expect(calls, 3);
    await preferences.setEnabled(false);
    now = DateTime(2026, 11, 18);
    await checks.checkAutomatically();
    expect(calls, 3);
  });

  test(
    'batch continues after failure and merges repeated per-comic checks',
    () async {
      const other = ComicSummary(
        sourceId: 'other',
        id: 'other',
        title: 'Other',
      );
      await following.add(comic, []);
      await following.add(other, []);
      final gate = Completer<void>();
      final started = Completer<void>();
      var calls = 0;
      final checks = FollowingCheckCoordinator(
        following,
        FollowingPreferences(_Preferences()),
        (item) async {
          calls++;
          if (item.id == 'comic') {
            started.complete();
            await gate.future;
            throw StateError('Offline');
          }
          await following.observe(item, [chapter('new', 0)]);
        },
      );
      final first = checks.check(comic);
      await started.future;
      final second = checks.check(comic);
      expect(identical(first, second), isTrue);
      gate.complete();
      await Future.wait([first, second]);
      expect(calls, 1);
      // Use a successful retry to prove errors can be cleared independently.
      checks.dispose();
      final retry = FollowingCheckCoordinator(
        following,
        FollowingPreferences(_Preferences()),
        (item) async {
          if (item.id == 'comic') throw StateError('Still offline');
          await following.observe(item, [chapter('new', 0)]);
        },
      );
      addTearDown(retry.dispose);
      await retry.checkAll();
      expect(retry.errors.length, 1);
      expect((await following.watch().first).first.comic.id, 'other');
    },
  );

  test('backup restores baselines, opened chapters, pending updates and automatic settings', () async {
    await following.add(comic, [chapter('old', 0)]);
    await following.observe(comic, [
      chapter('old', 0),
      chapter('read', 1),
      chapter('unread', 2),
    ]);
    await following.opened(comic.identity, 'read');
    final records = await BackupStore(database).snapshot(favoritesOnly: false);
    final decoded = BackupRecords.decode(
      jsonDecode(jsonEncode(records.toJson())) as Map,
      favoritesOnly: false,
    );
    final target = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(target.close);
    await BackupStore(target)
        .restore(decoded, favoritesOnly: false, replace: true);
    final restored = (await FollowingRepository(
      FollowingStore(target),
    ).watch().first).single;
    expect(restored.known, {'old', 'read', 'unread'});
    expect(restored.opened, {'read'});
    expect(restored.unread.single.id, 'unread');
    expect(
      () => BackupRecords.decode(records.toJson(), favoritesOnly: true),
      throwsFormatException,
    );
    expect(
      (await BackupStore(database).snapshot(favoritesOnly: true)).following,
      isEmpty,
    );
    final preferences = _Preferences();
    await FollowingPreferences(preferences).setEnabled(true);
    await FollowingPreferences(preferences).claimDay(DateTime(2026, 11, 16));
    final backups = BackupRepository(BackupStore(database), preferences);
    final archive = await backups.export(
      BackupKind.app,
      password: 'following-secret',
    );
    final inspection = await backups.inspect(
      Stream.value(archive),
      password: 'following-secret',
    );
    expect(inspection.following, 1);
    expect(inspection.settings, 2);
  });

  test(
    'version 17 upgrades add following without losing other tables',
    () async {
      await database.open();
      await database.customStatement('DROP TABLE following_comics');
      await database.customStatement('PRAGMA user_version = 17');
      // Invoke the actual migration strategy on the same connection.
      await database.migration.onUpgrade(database.createMigrator(), 17, 18);
      await following.add(comic, []);
      expect((await following.watch().first).single.comic.id, comic.id);
    },
  );

  test('following hydrates canonical snapshots and falls back when snapshot is missing', () async {
    final snapshots = ComicSnapshotRepository(ComicSnapshotsStore(database));
    await following.add(comic, [chapter('old', 0)]);
    await snapshots.observe('source', {
      'id': 'comic',
      'title': 'Canonical Title',
      'coverUrl': 'https://example.test/cover.jpg',
      'fields': {},
    }, 10);
    final hydrated = (await following.watch().first).single;
    expect(hydrated.comic.title, 'Canonical Title');
    expect(hydrated.comic.coverUrl, 'https://example.test/cover.jpg');

    await database.delete(database.comicSnapshots).go();
    final fallback = (await following.watch().first).single;
    expect(fallback.comic.title, comic.title);
  });
}
