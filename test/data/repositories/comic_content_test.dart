import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/services/database/app_database.dart' show AppDatabase;
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/following_store.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/stores/read_later_store.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/following.dart';
import 'package:oho/domain/reader.dart';

void main() {
  late AppDatabase database;
  late ComicSnapshotsStore store;
  late ComicSnapshotRepository content;
  const identity = ComicIdentity('source', 'comic');
  setUp(() {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    store = ComicSnapshotsStore(database);
    content = ComicSnapshotRepository(store);
  });
  tearDown(() => database.close());

  Map<String, Object?> comic(Object a, Object b, {bool observed = true}) => {
    'id': 'comic',
    'title': 'Comic',
    'observed': observed,
    'fields': {'a': a, 'b': b},
  };
  const unavailable = {'state': 'unavailable', 'reason': 'notRequested'};
  Map<String, Object?> value(String text) => {
    'state': 'value',
    'items': [
      {'text': text},
    ],
  };

  test('per-field ordering, unavailable does not advance, empty clears, cache skips', () async {
    await content.observe('source', comic(value('new'), unavailable), 20);
    await content.observe(
      'source',
      comic(value('old'), value('older but available')),
      10,
    );
    var saved = await store.load(identity);
    expect(saved!.fields['a']!.toJson(), value('new'));
    expect(saved.fields['b']!.toJson(), value('older but available'));
    await content.observe(
      'source',
      comic(value('cache'), value('cache'), observed: false),
      100,
    );
    await content.observe('source', comic({'state': 'empty'}, unavailable), 30);
    saved = await store.load(identity);
    expect(saved!.fields['a']!.toJson(), {'state': 'empty'});
    expect(saved.fields['b']!.toJson(), value('older but available'));
    expect(content.beginRequest(), greaterThan(30));
  });

  test('all local relationships read shared content and cannot overwrite it with cached seeds', () async {
    final favorites = FavoritesStore(database, store);
    final history = HistoryStore(database, store);
    final later = ReadLaterStore(database, store);
    final following = FollowingStore(database, store);
    final list = await favorites.createList('List');
    final cached = ComicSummary.fromJson(
      'source',
      comic(value('cached'), unavailable),
    );
    await favorites.add(
      [FavoriteItem(identity, 'Cached', summary: cached)],
      {list},
    );
    await later.add(cached);
    await history.save(
      comic: identity,
      chapterId: 'one',
      chapterNumber: 1,
      hasMultipleChapters: false,
      title: 'Chapter',
      summary: cached,
      pageCount: 4,
      position: const ReadingPosition(pageIndex: 2),
    );
    await following.add(
      FollowingEntry(comic: cached, addedAt: 1, known: const {}),
    );
    await content.observe('source', comic(value('fresh'), unavailable), 10);
    await later.add(cached);
    final favoriteSnap = await favorites.load();
    final favoriteSummary = favoriteSnap.summary(favoriteSnap.comics.single);
    final laterSummary = (await later.watch().first).single;
    final historyRow = (await history.watch().first).single;
    final followingRow = (await following.watch().first).single;
    expect(
      favoriteSummary.fields['a']!.toJson(),
      laterSummary.fields['a']!.toJson(),
    );
    expect(
      historyRow.snapshot!.fields['a']!.toJson(),
      laterSummary.fields['a']!.toJson(),
    );
    expect(
      followingRow.comic.fields['a']!.toJson(),
      laterSummary.fields['a']!.toJson(),
    );
    expect(laterSummary.fields['a']!.toJson(), value('fresh'));
    expect(historyRow.pageIndex, 2);
  });

  test(
    'validated retained declarations restore without installed sources',
    () async {
      final registry = SourceRegistry(
        SourcesStore(database),
        snapshots: content,
      );
      const declaration = <String, Object?>{
        'fields': <String, Object?>{},
        'list': <String, Object?>{},
        'detail': <Object?>[],
        'capabilities': <String, Object?>{},
      };
      await registry.retainDisplay('removed', declaration);
      registry.forget('removed');
      expect(registry.display('removed'), isNotNull);
      registry.dispose();
      final restored = SourceRegistry(
        SourcesStore(database),
        snapshots: content,
      );
      await restored.restoreDisplays();
      expect(restored.records, isEmpty);
      expect(restored.display('removed'), isNotNull);
      restored.dispose();
    },
  );

  test('schema 15 upgrade preserves favorites and reading progress', () async {
    final directory = await Directory.systemTemp.createTemp(
      'oho-content-migration',
    );
    final file = File('${directory.path}/database.sqlite');
    final old = AppDatabase.withExecutor(NativeDatabase(file));
    await old.open();
    final favorites = FavoritesStore(old);
    final list = await favorites.createList('Preserved');
    await favorites.add(
      const [FavoriteItem(ComicIdentity('source', 'comic'), 'Comic')],
      {list},
    );
    await HistoryStore(old).save(
      comic: identity,
      chapterId: 'one',
      chapterNumber: 1,
      hasMultipleChapters: false,
      title: 'Chapter',
      pageCount: 5,
      position: const ReadingPosition(pageIndex: 3, pageOffset: 0.5),
    );
    await old.customStatement('DROP TABLE comic_snapshots');
    await old.customStatement('DROP TABLE source_displays');
    await old.customStatement('PRAGMA user_version = 15');
    await old.close();
    final upgraded = AppDatabase.withExecutor(NativeDatabase(file));
    try {
      await upgraded.open();
      expect(
        (await FavoritesStore(upgraded).load()).memberships.single.listId,
        list,
      );
      expect((await HistoryStore(upgraded).find(identity))!.pageIndex, 3);
      expect(await ComicSnapshotsStore(upgraded).displays(), isEmpty);
    } finally {
      await upgraded.close();
      await directory.delete(recursive: true);
    }
  });

  test('only comic-returning successful hook observations ingest', () async {
    await content.observeResult(
      'source',
      'getSettings',
      comic(value('ignored'), unavailable),
      100,
    );
    expect(await store.load(identity), isNull);
    await content.observeResult('source', 'search', {
      'items': [comic(value('search'), unavailable)],
    }, 1);
    expect(
      (await store.load(identity))!.fields['a']!.toJson(),
      value('search'),
    );
  });
}
