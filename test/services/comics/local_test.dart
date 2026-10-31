import 'dart:collection';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/local.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/models/history/history.dart';

import '../../support/local_archive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Directory comicsDirectory;
  late File databaseFile;
  late AppDatabase database;
  late LocalComicsService store;

  Future<void> open() async {
    database = AppDatabase.withExecutor(NativeDatabase(databaseFile));
    await database.open();
    store = LocalComicsService(
      LocalComicsModel(LocalCatalogRepository(database)),
      comicsDirectory,
    );
    await store.initialize();
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_local_');
    comicsDirectory = Directory('${directory.path}/comics');
    databaseFile = File('${directory.path}/database.sqlite');
    await open();
  });
  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  test(
    'Imports independently of source, survives reopen, allows duplicates',
    () async {
      expect(await store.list(), isEmpty);
      final source = await File('${directory.path}/漫画.CBZ').writeAsBytes(
        comicZip({
          'pages/1.jpg': [1],
          'pages/2.jpg': [2],
        }),
      );
      final first = await store.importArchive('漫画.CBZ', source.openRead());
      final second = await store.importArchive('漫画.CBZ', source.openRead());
      expect(first.id, isNot(second.id));
      expect(first.title, '漫画');
      expect(first.pageCount, 2);
      expect((await store.list()).map((comic) => comic.id), [
        second.id,
        first.id,
      ]);
      await source.delete();
      await database.close();
      await open();
      expect(await store.list(), hasLength(2));
      final chapter = store.chapter(first);
      expect(chapter.title, '漫画');
      expect(await chapter.readPage(1), [2]);
      await expectLater(chapter.readPage(-1), throwsRangeError);
      await expectLater(chapter.readPage(first.pageCount), throwsRangeError);
      final files = await Directory('${comicsDirectory.path}/${first.id}')
          .list()
          .toList();
      expect(files, hasLength(2), reason: 'Only extracted pages are retained.');
    },
  );

  for (final (extension, fixture) in [
    ('rar', 'rar4.cbr'),
    ('CBR', 'rar5-solid.cbr'),
    ('7z', 'lzma.cb7'),
    ('CB7', 'lzma2-solid.cb7'),
  ]) {
    test(
      'Imports .$extension, persists pages and survives reopening',
      () async {
        final comic = await store.importArchive(
          '漫画.$extension',
          File('test/fixtures/archives/$fixture').openRead(),
        );
        expect(comic.title, '漫画');
        expect(comic.pageCount, 3);
        await database.close();
        await open();
        expect((await store.list()).single.id, comic.id);
        for (var index = 0; index < 3; index++) {
          expect(
            await store.chapter(comic).readPage(index),
            List.filled(4096, index + 1),
          );
        }
        expect(
          await Directory('${comicsDirectory.path}/${comic.id}').list().length,
          3,
        );
      },
    );
  }

  test(
    'Invalid and encrypted RAR/7z imports leave no records or files',
    () async {
      for (final extension in ['rar', 'cbr', '7z', 'cb7']) {
        await expectLater(
          store.importArchive('broken.$extension', Stream.value([1, 2, 3])),
          throwsFormatException,
        );
      }
      for (final extension in ['cbr', 'cb7']) {
        await expectLater(
          store.importArchive(
            'locked.$extension',
            File('test/fixtures/archives/encrypted.$extension').openRead(),
          ),
          throwsFormatException,
        );
      }
      await expectLater(
        store.importArchive('no-extension', Stream.value([1])),
        throwsFormatException,
      );
      expect(await store.list(), isEmpty);
      expect(await comicsDirectory.list().toList(), isEmpty);
    },
  );

  test('Persisted directory chapters can be read without an archive', () async {
    final pages = await Directory('${comicsDirectory.path}/folder-only')
        .create();
    await File('${pages.path}/0.page').writeAsBytes([1]);
    await File('${pages.path}/1.page').writeAsBytes([2]);
    await LocalCatalogRepository(database).insert(
      id: 'folder-only',
      title: 'Folder',
      pageCount: 2,
      importedAt: DateTime.now(),
    );
    await store.initialize();
    final comic = (await store.list()).single;
    final chapter = store.chapter(comic);
    expect(chapter.title, 'Folder');
    expect(chapter.pageCount, 2);
    expect(await chapter.readPage(0), [1]);
    expect(await chapter.readPage(1), [2]);
  });

  test(
    'Failed metadata insertion discards already-published private files',
    () async {
      final catalog = LocalComicsService(
        LocalComicsModel(_RejectingRepository(database)),
        comicsDirectory,
      );
      await expectLater(
        catalog.importArchive(
          'rejected.zip',
          Stream.value(
            comicZip({
              '1.jpg': [1],
            }),
          ),
        ),
        throwsStateError,
      );
      expect(await store.list(), isEmpty);
      expect(await comicsDirectory.list().toList(), isEmpty);
    },
  );

  test(
    'History failure rolls back catalog and history before any file deletion',
    () async {
      final history = _FailingHistory(HistoryRepository(database));
      final catalog = LocalComicsService(
        LocalComicsModel(LocalCatalogRepository(database), history: history),
        comicsDirectory,
      );
      final comic = await catalog.importArchive(
        'saved.zip',
        Stream.value(
          comicZip({
            '1.jpg': [1],
          }),
        ),
      );
      final identity = ComicIdentity.local(comic.id);
      await history.save(
        comic: identity,
        chapterId: 'main',
        title: comic.title,
        pageCount: 1,
        position: const ReadingPosition(),
      );
      await expectLater(catalog.delete({comic.id}), throwsStateError);
      expect((await catalog.list()).single.id, comic.id);
      expect(await history.find(identity), isNotNull);
      expect(await catalog.chapter(comic).readPage(0), [1]);
    },
  );

  test(
    'Failed file cleanup keeps deletion committed and startup retries cleanup',
    () async {
      final catalog = LocalComicsService(
        LocalComicsModel(LocalCatalogRepository(database)),
        comicsDirectory,
        removeDirectory: (_) async =>
            throw const FileSystemException('file cleanup failed'),
      );
      final comic = await catalog.importArchive(
        'saved.zip',
        Stream.value(
          comicZip({
            '1.jpg': [1],
          }),
        ),
      );
      await expectLater(
        catalog.delete({comic.id}),
        throwsA(isA<FileSystemException>()),
      );
      expect(await catalog.list(), isEmpty);
      expect(await comicsDirectory.list().toList(), hasLength(1));
      await store.initialize();
      expect(await comicsDirectory.list().toList(), isEmpty);
    },
  );

  test(
    'Oversized source streams fail before writing the excess chunk',
    () async {
      await expectLater(
        store.importArchive('large.zip', Stream.value(_OversizedChunk())),
        throwsFormatException,
      );
      expect(await store.list(), isEmpty);
      expect(await comicsDirectory.list().toList(), isEmpty);
    },
  );

  test('Failed imports leave no record or partial files', () async {
    for (final bytes in [
      comicZip({
        'notes.txt': [1],
      }),
      comicZip({'1.jpg': []}),
      comicZip({
        '1.jpg': [1],
        '2.jpg': [],
      }),
      [1, 2, 3],
    ]) {
      await expectLater(
        store.importArchive('bad.zip', Stream.value(bytes)),
        throwsFormatException,
      );
      expect(await store.list(), isEmpty);
      expect(await comicsDirectory.list().toList(), isEmpty);
    }
    await expectLater(
      store.importArchive('invalid.pdf', Stream.value([1])),
      throwsFormatException,
    );
    await expectLater(
      store.importArchive(
        'failed.zip',
        Stream.error(const FileSystemException('read failed')),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await comicsDirectory.list().toList(), isEmpty);
  });

  test('Startup discards interrupted imports, including renamed but uncommitted ones', () async {
    final saved = await store.importArchive(
      'saved.zip',
      Stream.value(
        comicZip({
          '1.jpg': [1],
        }),
      ),
    );
    await Directory('${comicsDirectory.path}/interrupted.pending').create();
    await File('${comicsDirectory.path}/interrupted.pending/source.zip')
        .writeAsBytes([1]);
    await Directory('${comicsDirectory.path}/uncommitted').create();
    await File('${comicsDirectory.path}/uncommitted/0.page').writeAsBytes([2]);
    await database.close();
    await open();
    expect((await comicsDirectory.list().toList()).map((entry) => entry.path), [
      '${comicsDirectory.path}${Platform.pathSeparator}${saved.id}',
    ]);
    expect(await store.chapter(saved).readPage(0), [1]);
  });

  test(
    'Batch deletion removes private data, not originals or other comics',
    () async {
      final source = await File('${directory.path}/original.zip').writeAsBytes(
        comicZip({
          '1.jpg': [1],
        }),
      );
      final first = await store.importArchive(
        'original.zip',
        source.openRead(),
      );
      final second = await store.importArchive(
        'original.zip',
        source.openRead(),
      );
      final retained = await store.importArchive(
        'retained.zip',
        source.openRead(),
      );
      await store.delete({first.id, second.id, '../original.zip'});
      expect((await store.list()).map((comic) => comic.id), [retained.id]);
      expect(
        await Directory('${comicsDirectory.path}/${first.id}').exists(),
        isFalse,
      );
      expect(
        await Directory('${comicsDirectory.path}/${second.id}').exists(),
        isFalse,
      );
      expect(await source.exists(), isTrue);
      expect(await store.chapter(retained).readPage(0), [1]);
      // A process killed after deleting metadata leaves an orphan for startup.
      await (database.delete(
        database.localComics,
      )..where((table) => table.id.equals(retained.id))).go();
      await database.close();
      await open();
      expect(await comicsDirectory.list().toList(), isEmpty);
    },
  );
}

class _RejectingRepository extends LocalCatalogRepository {
  _RejectingRepository(super.database);

  @override
  Future<void> insert({
    required String id,
    required String title,
    required int pageCount,
    required DateTime importedAt,
  }) async {
    throw StateError('metadata write failed');
  }
}

class _FailingHistory extends History {
  _FailingHistory(super.repository);

  @override
  Future<void> delete(Iterable<ComicIdentity> comics) async {
    await super.delete(comics);
    throw StateError('history cleanup failed');
  }
}

/// Reports the boundary size without allocating or writing gigabytes in a test.
class _OversizedChunk extends ListBase<int> {
  @override
  int get length => LocalComicsService.maxArchiveBytes + 1;

  @override
  set length(int value) => throw UnsupportedError('Read-only fixture');

  @override
  int operator [](int index) =>
      throw StateError('Excess bytes must not be read');

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('Read-only fixture');
}
