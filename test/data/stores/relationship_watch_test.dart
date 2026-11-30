import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/database/app_database.dart' show AppDatabase;
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/following_store.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/stores/read_later_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/following.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';

Future<void> _expectUpdate<T>(
  StreamIterator<T> stream,
  bool Function(T) matches,
) async {
  await (() async {
    while (await stream.moveNext()) {
      if (matches(stream.current)) return;
    }
    fail('Watch ended before the expected update');
  })().timeout(const Duration(seconds: 2));
}

void main() {
  const comic = ComicSummary(sourceId: 'site', id: 'comic', title: 'Comic');
  const orders = [
    ['history', 'favorites', 'readLater', 'following'],
    ['history', 'readLater', 'following', 'favorites'],
    ['favorites', 'following', 'history', 'readLater'],
    ['favorites', 'readLater', 'history', 'following'],
    ['readLater', 'history', 'favorites', 'following'],
    ['following', 'readLater', 'favorites', 'history'],
  ];

  for (final order in orders) {
    test(
      'relationship watches remain independent: ${order.join(', ')}',
      () async {
        final database = AppDatabase.withExecutor(NativeDatabase.memory());
        final snapshots = ComicSnapshotsStore(database);
        final favorites = FavoritesStore(database, snapshots);
        final history = HistoryStore(database, snapshots);
        final readLater = ReadLaterStore(database, snapshots);
        final following = FollowingStore(database, snapshots);
        final cancel = <Future<void> Function()>[];
        addTearDown(() async {
          for (final close in cancel.reversed) {
            await close();
          }
          await database.close();
        });

        await readLater.add(comic);
        await history.save(
          comic: comic.identity,
          chapterId: 'chapter',
          chapterNumber: 1,
          hasMultipleChapters: false,
          title: 'Chapter',
          pageCount: 10,
          position: const ReadingPosition(),
        );
        await following.add(
          FollowingEntry(comic: comic, addedAt: 1, known: const {}),
        );
        final listId = await favorites.createList('Original');

        late StreamIterator<FavoritesSnapshot> favoriteEvents;
        late StreamIterator<List<HistoryEntry>> historyEvents;
        late StreamIterator<List<ComicSummary>> readLaterEvents;
        late StreamIterator<List<FollowingEntry>> followingEvents;
        for (final name in order) {
          switch (name) {
            case 'favorites':
              favoriteEvents = StreamIterator(favorites.watch());
              cancel.add(favoriteEvents.cancel);
              expect(await favoriteEvents.moveNext(), isTrue);
            case 'history':
              historyEvents = StreamIterator(history.watch());
              cancel.add(historyEvents.cancel);
              expect(await historyEvents.moveNext(), isTrue);
            case 'readLater':
              readLaterEvents = StreamIterator(readLater.watch());
              cancel.add(readLaterEvents.cancel);
              expect(await readLaterEvents.moveNext(), isTrue);
            case 'following':
              followingEvents = StreamIterator(following.watch());
              cancel.add(followingEvents.cancel);
              expect(await followingEvents.moveNext(), isTrue);
          }
        }

        // Relationship-only changes must notify even without a snapshot update.
        await readLater.delete([comic.identity]);
        expect(await database.select(database.readLaterComics).get(), isEmpty);
        await _expectUpdate(readLaterEvents, (rows) => rows.isEmpty);

        await history.delete([comic.identity]);
        await _expectUpdate(historyEvents, (rows) => rows.isEmpty);

        await favorites.renameList(listId, 'Renamed');
        await _expectUpdate(
          favoriteEvents,
          (records) => records.lists.any(
            (list) => list.id == listId && list.name == 'Renamed',
          ),
        );

        await snapshots.observe('site', {
          'id': 'comic',
          'title': 'Updated Title',
          'fields': {},
        }, 10);
        await _expectUpdate(
          followingEvents,
          (rows) => rows.single.comic.title == 'Updated Title',
        );

        await following.delete(comic.identity);
        await _expectUpdate(followingEvents, (rows) => rows.isEmpty);

        // Repeated toggles must keep publishing the current queue membership.
        for (var i = 0; i < 2; i++) {
          await readLater.add(comic);
          await _expectUpdate(readLaterEvents, (rows) => rows.length == 1);
          await readLater.delete([comic.identity]);
          await _expectUpdate(readLaterEvents, (rows) => rows.isEmpty);
        }
      },
    );
  }
}
