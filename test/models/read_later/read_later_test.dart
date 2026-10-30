import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/read_later.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/read_later/read_later.dart';

void main() {
  const first = ComicSummary(sourceId: 'alpha', id: 'one', title: 'First');
  const second = ComicSummary(sourceId: 'beta', id: 'one', title: 'Second');

  test(
    'Queue deduplicates by source and id, orders additions, and removes',
    () async {
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final queue = ReadLater(ReadLaterRepository(database));
      await queue.add(first);
      await queue.add(second);
      await queue.add(first);
      expect((await queue.watch().first).map((c) => c.title), [
        'Second',
        'First',
      ]);
      await queue.delete([first.identity]);
      expect((await queue.watch().first).single.title, 'Second');
      await queue.add(first);
      expect((await queue.watch().first).map((c) => c.title), [
        'First',
        'Second',
      ]);
      await queue.delete([first.identity, second.identity]);
      expect(await queue.watch().first, isEmpty);
    },
  );

  test('Queue persists title and cover across database reopening', () async {
    final directory = await Directory.systemTemp.createTemp('oho_read_later_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/queue.sqlite');
    final database = AppDatabase.withExecutor(NativeDatabase(file));
    await ReadLater(ReadLaterRepository(database)).add(
      const ComicSummary(
        sourceId: 'alpha',
        id: 'one',
        title: 'Persisted',
        coverUrl: 'https://example.test/cover.png',
      ),
    );
    await database.close();
    final reopened = AppDatabase.withExecutor(NativeDatabase(file));
    addTearDown(reopened.close);
    final comic = (await ReadLater(
      ReadLaterRepository(reopened),
    ).watch().first).single;
    expect(comic.identity.key, first.identity.key);
    expect(comic.title, 'Persisted');
    expect(comic.coverUrl, 'https://example.test/cover.png');
  });
}
