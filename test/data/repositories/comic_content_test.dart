import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_snapshot_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/stores/read_later_store.dart';
import 'package:oho/data/stores/sources_store.dart';

void main() {
  late AppDatabase database;
  late ComicSnapshotsStore store;
  late ComicSnapshotRepository content;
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
    var saved = await store.load('source', 'comic');
    expect((saved!['fields'] as Map)['a'], value('new'));
    expect((saved['fields'] as Map)['b'], value('older but available'));
    await content.observe(
      'source',
      comic(value('cache'), value('cache'), observed: false),
      100,
    );
    await content.observe('source', comic({'state': 'empty'}, unavailable), 30);
    saved = await store.load('source', 'comic');
    expect((saved!['fields'] as Map)['a'], {'state': 'empty'});
    expect((saved['fields'] as Map)['b'], value('older but available'));
    expect(content.beginRequest(), greaterThan(30));
  });

  test('all local relationships read shared content and cannot overwrite it with cached seeds', () async {
    final favorites = FavoritesStore(database);
    final history = HistoryStore(database);
    final later = ReadLaterStore(database);
    final list = await favorites.createList('List');
    final cached = jsonEncode(comic(value('cached'), unavailable));
    await favorites.add(
      [(source: 'source', id: 'comic', title: 'Cached')],
      {list},
      metadata: {
        jsonEncode(['source', 'comic']): cached,
      },
    );
    await later.add(
      source: 'source',
      comicId: 'comic',
      title: 'Cached',
      summaryJson: cached,
    );
    await history.save(
      source: 'source',
      comicId: 'comic',
      chapterId: 'one',
      chapterNumber: 1,
      hasMultipleChapters: false,
      title: 'Chapter',
      summaryJson: cached,
      pageCount: 4,
      pageIndex: 2,
      pageOffset: 0,
      completed: false,
    );
    await content.observe('source', comic(value('fresh'), unavailable), 10);
    await later.add(
      source: 'source',
      comicId: 'comic',
      title: 'Cached',
      summaryJson: cached,
    );
    final favoriteJson =
        jsonDecode((await favorites.load()).comics.single.metadata!) as Map;
    final laterJson =
        jsonDecode((await later.watch().first).single.summaryJson!) as Map;
    final historyRow = (await history.watch().first).single;
    expect(favoriteJson['fields'], laterJson['fields']);
    expect(
      (jsonDecode(historyRow.summaryJson!) as Map)['fields'],
      laterJson['fields'],
    );
    expect((laterJson['fields'] as Map)['a'], value('fresh'));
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
      [(source: 'source', id: 'comic', title: 'Comic')],
      {list},
    );
    await HistoryStore(old).save(
      source: 'source',
      comicId: 'comic',
      chapterId: 'one',
      chapterNumber: 1,
      hasMultipleChapters: false,
      title: 'Chapter',
      pageCount: 5,
      pageIndex: 3,
      pageOffset: 0.5,
      completed: false,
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
      expect(
        (await HistoryStore(upgraded).find('source', 'comic'))!.pageIndex,
        3,
      );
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
    expect(await store.load('source', 'comic'), isNull);
    await content.observeResult('source', 'search', {
      'items': [comic(value('search'), unavailable)],
    }, 1);
    expect(
      ((await store.load('source', 'comic'))!['fields'] as Map)['a'],
      value('search'),
    );
  });
}
