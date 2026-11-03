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

  // 保留理由：目录导入必须是独立副本，不能因删除源目录丢失页面；扫描不能越层。
  // 成本：几个单字节文件和一次数据库重开。
  test('Image directory copies only direct images in natural order', () async {
    final source = await Directory('${directory.path}/book').create();
    await File('${source.path}/10.JPG').writeAsBytes([10]);
    await File('${source.path}/2.png').writeAsBytes([2]);
    await File('${source.path}/notes.txt').writeAsBytes([99]);
    final nested = await Directory('${source.path}/nested').create();
    await File('${nested.path}/1.jpg').writeAsBytes([99]);
    final comic = await store.importDirectory(
      source.path,
      LocalDirectoryImport.images,
    );
    expect(comic.title, 'book');
    expect(comic.pageCount, 2);
    expect(comic.chapters.single.title, 'book');
    await source.delete(recursive: true);
    await database.close();
    await open();
    final saved = (await store.list()).single;
    expect(await store.chapter(saved).readPage(0), [2]);
    expect(await store.chapter(saved).readPage(1), [10]);
  });

  // 保留理由：章节身份和排序必须持久化，否则重开后会读错章节或覆盖阅读进度。
  // 成本：三个微型章节目录、一次重开及统一目录服务读取。
  test(
    'Folder chapters persist, skip empty folders and ignore deeper images',
    () async {
      final source = await Directory('${directory.path}/book').create();
      for (final name in ['10', '2', 'empty']) {
        await Directory('${source.path}/$name').create();
      }
      await File('${source.path}/2/1.jpg').writeAsBytes([2]);
      await File('${source.path}/10/1.jpg').writeAsBytes([10]);
      await File('${source.path}/root.jpg').writeAsBytes([99]);
      await Directory('${source.path}/empty/nested').create();
      await File('${source.path}/empty/nested/1.jpg').writeAsBytes([99]);
      final comic = await store.importDirectory(
        source.path,
        LocalDirectoryImport.chapterFolders,
      );
      await database.close();
      await open();
      final service = ComicsService(local: store);
      final identity = ComicIdentity.local(comic.id);
      final chapters = service.directory(identity);
      await chapters.loadAll();
      expect(chapters.items.map((chapter) => chapter.title), ['2', '10']);
      expect(await chapters.adjacent('main', 1), '1');
      expect(await (await service.chapter(identity, '1')).readPage(0), [10]);
      expect(await service.cover(comic.summary), [2]);
    },
  );

  // 保留理由：后续章节损坏时不能发布半本漫画或清理原文件。
  // 成本：两个单页 ZIP、一个损坏文件，无真实漫画或引擎。
  test(
    'Archive directory is ordered and rolls back all chapters on failure',
    () async {
      final source = await Directory('${directory.path}/book').create();
      await File('${source.path}/10.cbz').writeAsBytes(
        comicZip({
          '1.jpg': [10],
        }),
      );
      await File('${source.path}/2.zip').writeAsBytes(
        comicZip({
          '1.jpg': [2],
        }),
      );
      final comic = await store.importDirectory(
        source.path,
        LocalDirectoryImport.archives,
      );
      expect(comic.chapters.map((chapter) => chapter.title), ['2', '10']);
      expect(await store.chapter(comic, '1').readPage(0), [10]);
      await File('${source.path}/20.zip').writeAsBytes([0]);
      await expectLater(
        store.importDirectory(source.path, LocalDirectoryImport.archives),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.path,
            'path',
            endsWith('20.zip'),
          ),
        ),
      );
      expect((await store.list()).map((comic) => comic.id), [comic.id]);
      expect((await comicsDirectory.list().toList()).length, 1);
      expect(await File('${source.path}/20.zip').exists(), isTrue);
    },
  );

  // 保留理由：跨表删除失败时，不能先销毁无法重新获取的漫画文件和历史。
  // 成本：临时 SQLite、单页 ZIP 和故障注入，不运行 UI。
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
        chapterNumber: 1,
        hasMultipleChapters: false,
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

  // 保留理由：启动会递归清理孤儿目录，必须证明它不会误删已提交的漫画。
  // 成本：两个小目录、单页 ZIP 和一次数据库重开。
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

  // 保留理由：批量删除和路径穿越不能触及原文件或未选中的漫画；误删不可逆。
  // 成本：三个单页副本和一次重开，无真实漫画资源。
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
      await (database.delete(
        database.localComics,
      )..where((table) => table.id.equals(retained.id))).go();
      await database.close();
      await open();
      expect(await comicsDirectory.list().toList(), isEmpty);
    },
  );
}

class _FailingHistory extends History {
  _FailingHistory(super.repository);

  @override
  Future<void> delete(Iterable<ComicIdentity> comics) async {
    await super.delete(comics);
    throw StateError('history cleanup failed');
  }
}
