import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/imported_comics_store.dart';

void main() {
  late AppDatabase database;
  late ImportedComicsStore store;
  late Directory directory;
  late ImportedComicsRepository repository;

  setUp(() async {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    store = ImportedComicsStore(database);
    directory = await Directory.systemTemp.createTemp('local-chapters-');
    repository = ImportedComicsRepository(store, directory);
    await store.insert(
      id: 'book',
      title: 'Book',
      pageCount: 3,
      importedAt: DateTime(2026),
      chapters: jsonEncode({
        'items': [
          for (var i = 0; i < 3; i++)
            {
              'id': 'chapter-$i',
              'title': 'Chapter $i',
              'pageCount': 1,
              'fileId': '$i',
            },
        ],
        'metadata': {},
      }),
    );
    for (var i = 0; i < 3; i++) {
      final folder = await Directory('${directory.path}/book/$i')
          .create(recursive: true);
      await File('${folder.path}/0.page').writeAsBytes([i]);
    }
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  test('deleting a chapter preserves ordered content and import date after restart', () async {
    final original = (await repository.list()).single;
    repository.chapter(original, 'chapter-0');
    await repository.cover('book');
    await repository.deleteChapters('book', {'chapter-0'});
    final updated = (await repository.list()).single;
    expect(updated.chapters.map((c) => c.id), ['chapter-1', 'chapter-2']);
    expect(updated.pageCount, 2);
    expect(updated.importedAt, original.importedAt);
    expect(await repository.cover('book'), [1]);
    expect(await Directory('${directory.path}/book/0').exists(), isFalse);
    repository = ImportedComicsRepository(store, directory);
    await repository.initialize();
    final restored = (await repository.list()).single;
    expect(await repository.chapter(restored, 'chapter-2').readPage(0), [2]);
  });

  test('deleting every chapter removes the comic and files', () async {
    await repository.deleteChapters('book', {
      'chapter-0',
      'chapter-1',
      'chapter-2',
    });
    expect(await repository.list(), isEmpty);
    expect(await Directory('${directory.path}/book').exists(), isFalse);
  });

  test(
    'failed staging leaves the original catalog and content intact',
    () async {
      await File('${directory.path}/book/2/0.page').delete();
      await expectLater(
        repository.deleteChapters('book', {'chapter-0'}),
        throwsA(isA<FileSystemException>()),
      );
      final comic = (await repository.list()).single;
      expect(comic.chapters, hasLength(3));
      expect(await repository.chapter(comic, 'chapter-0').readPage(0), [0]);
      expect(
        await Directory('${directory.path}/book.pending').exists(),
        isFalse,
      );
    },
  );
}
