import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';

void main() {
  late AppDatabase database;
  late Favorites store;
  const first = FavoriteItem(ComicIdentity.local('one'), 'First');
  const second = FavoriteItem(ComicIdentity('online', 'one'), 'Second');

  setUp(() {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    store = Favorites(FavoritesRepository(database));
  });
  tearDown(() => database.close());

  test('Editing memberships is atomic and preserves retained membership timestamps', () async {
    final a = await store.createList('A');
    final b = await store.createList('B');
    await store.add([second], {a, b});
    final before = await store.load();
    final retained = before.memberships.singleWhere((m) => m.listId == b);
    await expectLater(store.setLists(second, {-1}), throwsStateError);
    expect(
      (await store.load()).memberships.toSet(),
      before.memberships.toSet(),
    );
    await store.setLists(second, {b});
    expect((await store.load()).memberships.single, retained);
    await store.setLists(second, {});
    expect((await store.load()).contains(second.identity), isFalse);
  });

  test(
    'Multi-list membership deduplicates and preserves both orderings',
    () async {
      final a = await store.createList('A');
      final b = await store.createList('B');
      await store.add([first], {a});
      await store.add([second], {a, b});
      await store.add([first], {b});
      final before = await store.load();
      expect(before.comics.map((c) => c.title), ['Second', 'First']);
      expect(before.inList(a).map((c) => c.title), ['Second', 'First']);
      expect(before.inList(b).map((c) => c.title), ['First', 'Second']);
      expect(before.memberships, hasLength(4));
      await store.add([first, second, first], {a, b});
      final after = await store.load();
      expect(after.comics, before.comics);
      expect(after.memberships.toSet(), before.memberships.toSet());
    },
  );

  test(
    'Last membership removal clears badge without deleting history',
    () async {
      final a = await store.createList('A');
      final b = await store.createList('B');
      await store.add([first], {a, b});
      final history = History(HistoryRepository(database));
      await history.save(
        comic: first.identity,
        chapterId: 'main',
        title: first.title,
        pageCount: 5,
        position: const ReadingPosition(pageIndex: 2),
      );
      await store.remove([first.identity], listId: a);
      expect((await store.load()).contains(first.identity), isTrue);
      await store.remove([first.identity], listId: b);
      final snapshot = await store.load();
      expect(snapshot.comics, isEmpty);
      expect(snapshot.memberships, isEmpty);
      expect((await history.find(first.identity))!.pageIndex, 2);
      await store.add([first], {a, b});
      await store.remove([first.identity]);
      expect((await store.load()).comics, isEmpty);
    },
  );

  test(
    'Deleting a list only cancels orphaned favorites and resets default',
    () async {
      final a = await store.createList('A');
      final b = await store.createList('B');
      await store.add([first], {a, b});
      await store.add([second], {a});
      await store.setDefault(a);
      await store.deleteList(a);
      final snapshot = await store.load();
      expect(snapshot.defaultListId, isNull);
      expect(snapshot.lists.map((list) => list.id), [b]);
      expect(snapshot.comics.single.title, 'First');
      expect(snapshot.memberships.single.listId, b);
    },
  );

  test(
    'Invalid membership is rejected atomically and names are unique',
    () async {
      final a = await store.createList(' A ');
      await expectLater(store.createList('A'), throwsA(anything));
      await expectLater(
        Future.sync(() => store.createList('  ')),
        throwsArgumentError,
      );
      await expectLater(
        Future.sync(() => store.createList('全部收藏')),
        throwsArgumentError,
      );
      await expectLater(store.add([first], {}), throwsArgumentError);
      await expectLater(store.add([first], {a, -1}), throwsStateError);
      expect((await store.load()).comics, isEmpty);
      await store.renameList(a, 'Renamed');
      expect((await store.load()).lists.single.name, 'Renamed');
      await expectLater(store.setDefault(-1), throwsStateError);
    },
  );

  test('Watch reacts to membership and list changes', () async {
    final events = <FavoritesSnapshot>[];
    final subscription = store.watch().listen(events.add);
    addTearDown(subscription.cancel);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final a = await store.createList('A');
    await store.add([first], {a});
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(events.last.contains(first.identity), isTrue);
    await store.deleteList(a);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(events.last.comics, isEmpty);
    expect(events.last.lists, isEmpty);
  });

  test('Lists, membership and default survive reopening', () async {
    final directory = await Directory.systemTemp.createTemp('oho_favorites_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/favorites.sqlite');
    await database.close();
    final persistent = AppDatabase.withExecutor(NativeDatabase(file));
    final original = Favorites(FavoritesRepository(persistent));
    final id = await original.createList('Persisted');
    await original.add([first], {id});
    await original.setDefault(id);
    await persistent.close();
    final reopened = AppDatabase.withExecutor(NativeDatabase(file));
    try {
      final snapshot = await Favorites(FavoritesRepository(reopened)).load();
      expect(snapshot.defaultListId, id);
      expect(snapshot.inList(id).single.title, 'First');
    } finally {
      await reopened.close();
    }
  });
}
