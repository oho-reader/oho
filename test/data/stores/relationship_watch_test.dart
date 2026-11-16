import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/stores/read_later_store.dart';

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
  const orders = [
    ['history', 'favorites', 'readLater'],
    ['history', 'readLater', 'favorites'],
    ['favorites', 'history', 'readLater'],
    ['favorites', 'readLater', 'history'],
    ['readLater', 'history', 'favorites'],
    ['readLater', 'favorites', 'history'],
  ];

  for (final order in orders) {
    test(
      'relationship watches remain independent: ${order.join(', ')}',
      () async {
        final database = AppDatabase.withExecutor(NativeDatabase.memory());
        final favorites = FavoritesStore(database);
        final history = HistoryStore(database);
        final readLater = ReadLaterStore(database);
        final cancel = <Future<void> Function()>[];
        addTearDown(() async {
          for (final close in cancel.reversed) {
            await close();
          }
          await database.close();
        });

        await readLater.add(source: 'site', comicId: 'comic', title: 'Comic');
        await history.save(
          source: 'site',
          comicId: 'comic',
          chapterId: 'chapter',
          chapterNumber: 1,
          hasMultipleChapters: false,
          title: 'Chapter',
          pageCount: 10,
          pageIndex: 0,
          pageOffset: 0,
          completed: false,
        );
        final listId = await favorites.createList('Original');

        late StreamIterator<FavoritesRecords> favoriteEvents;
        late StreamIterator<List<StoredHistoryEntry>> historyEvents;
        late StreamIterator<List<StoredReadLaterEntry>> readLaterEvents;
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
          }
        }

        // Relationship-only changes must notify even without a snapshot update.
        await readLater.delete([(source: 'site', id: 'comic')]);
        expect(await database.select(database.readLaterComics).get(), isEmpty);
        await _expectUpdate(readLaterEvents, (rows) => rows.isEmpty);

        await history.delete([(source: 'site', id: 'comic')]);
        await _expectUpdate(historyEvents, (rows) => rows.isEmpty);

        await favorites.renameList(listId, 'Renamed');
        await _expectUpdate(
          favoriteEvents,
          (records) => records.lists.any(
            (list) => list.id == listId && list.name == 'Renamed',
          ),
        );

        // Repeated toggles must keep publishing the current queue membership.
        for (var i = 0; i < 2; i++) {
          await readLater.add(source: 'site', comicId: 'comic', title: 'Comic');
          await _expectUpdate(readLaterEvents, (rows) => rows.length == 1);
          await readLater.delete([(source: 'site', id: 'comic')]);
          await _expectUpdate(readLaterEvents, (rows) => rows.isEmpty);
        }
      },
    );
  }
}
