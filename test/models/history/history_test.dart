import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/history.dart';
import 'package:oho/models/history/history.dart';

void main() {
  test(
    'History deduplicates comics, orders recent reads, and owns progress',
    () async {
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final history = History(HistoryRepository(database));
      const first = ComicIdentity.local('one');
      const second = ComicIdentity('source', 'one');
      Future<void> save(ComicIdentity comic, int page) => history.save(
        comic: comic,
        chapterId: 'chapter',
        title: comic.source,
        pageCount: 5,
        position: ReadingPosition(pageIndex: page, pageOffset: 0.25),
      );
      await save(first, 0);
      await save(second, 1);
      await save(first, 3);
      final entries = await history.watch().first;
      expect(entries, hasLength(2));
      expect(entries.first.identity.key, first.key);
      expect((await history.find(first))!.position.pageIndex, 3);
      expect((await history.find(first))!.position.pageOffset, 0.25);
      await history.delete([first]);
      expect(await history.find(first), isNull);
      expect((await history.find(second))!.pageIndex, 1);
      await expectLater(save(second, 5), throwsArgumentError);
    },
  );

  test('Progress survives database close and reopening', () async {
    final directory = await Directory.systemTemp.createTemp('oho_history_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/history.sqlite');
    const comic = ComicIdentity.local('persisted');
    final database = AppDatabase.withExecutor(NativeDatabase(file));
    await History(HistoryRepository(database)).save(
      comic: comic,
      chapterId: 'last-chapter',
      title: '正文',
      summary: const ComicSummary(
        sourceId: 'local',
        id: 'persisted',
        title: 'Persisted comic',
        coverUrl: 'https://example.test/cover.png',
      ),
      pageCount: 8,
      position: const ReadingPosition(
        pageIndex: 7,
        pageOffset: 0.6,
        completed: true,
      ),
    );
    await database.close();
    final reopened = AppDatabase.withExecutor(NativeDatabase(file));
    addTearDown(reopened.close);
    final entry = (await History(HistoryRepository(reopened)).find(comic))!;
    expect(entry.chapterId, 'last-chapter');
    expect(entry.title, '正文');
    expect(entry.summary.title, 'Persisted comic');
    expect(entry.summary.coverUrl, 'https://example.test/cover.png');
    expect(entry.pageIndex, 7);
    expect(entry.pageOffset, 0.6);
    expect(entry.completed, isTrue);
  });
}
