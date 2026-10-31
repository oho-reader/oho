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
