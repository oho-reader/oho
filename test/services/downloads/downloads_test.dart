import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class TestChapter implements ReadingChapter {
  TestChapter(this.read);
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 3;
  final Future<Uint8List> Function(int) read;
  @override
  Future<Uint8List> readPage(int index) => read(index);
}

const comic = ComicSummary(
  sourceId: 'source',
  id: '../../comic',
  title: 'Comic',
);
const first = ComicChapter(
  id: '../first',
  title: 'First',
  order: 1,
  groupId: 'volume-1',
  group: '第一卷',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase db;
  late DownloadService downloads;
  late Future<ReadingChapter> Function(ComicIdentity, String) load;
  final reads = <String>[];

  Future<DownloadService> create() async {
    final result = DownloadService(
      DownloadsModel(DownloadsRepository(db)),
      Directory('${directory.path}/pages'),
      loadChapter: (identity, chapter) => load(identity, chapter),
      validateImage: (bytes) async {
        if (bytes.isEmpty || bytes.first == 0) {
          throw const FormatException('bad image');
        }
      },
    );
    await result.initialize(monitorNetwork: false);
    return result;
  }

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    directory = await Directory.systemTemp.createTemp('oho_downloads_');
    db = AppDatabase.withExecutor(
      NativeDatabase(File('${directory.path}/db.sqlite')),
    );
    await db.open();
    reads.clear();
    load = (_, id) async => TestChapter((index) async {
      reads.add('$id:$index');
      return Uint8List.fromList([index + 1]);
    });
    downloads = await create();
  });
  tearDown(() async {
    await downloads.close();
    await db.close();
    await directory.delete(recursive: true);
  });

  // 保留理由：重启不能遗失已下载页；源消失后，本地已完成内容仍须可用。
  // 成本：三页 fake 数据、临时 SQLite，无网络和图片解码。
  test('queue survives database reopen, startup is paused, completed pages are reused', () async {
    load = (_, id) async => TestChapter((index) async {
      reads.add('$id:$index');
      if (index == 2) throw StateError('offline');
      return Uint8List.fromList([1]);
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    await downloads.idle;
    expect(downloads.tasks.single.completed, 2);
    expect(downloads.tasks.single.state, DownloadState.failed);
    await downloads.close();
    await db.close();
    db = AppDatabase.withExecutor(
      NativeDatabase(File('${directory.path}/db.sqlite')),
    );
    await db.open();
    downloads = await create();
    reads.clear();
    load = (_, id) async => TestChapter((index) async {
      reads.add('$id:$index');
      return Uint8List.fromList([1]);
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.idle;
    expect(reads, isEmpty);
    expect(downloads.tasks.single.state, DownloadState.paused);
    expect(downloads.tasks.single.completed, 2);
    expect(downloads.tasks.single.content.chapter.groupId, 'volume-1');
    expect(downloads.tasks.single.content.chapter.group, '第一卷');
    await downloads.resume();
    await downloads.idle;
    expect(reads, ['${first.id}:2']);
    expect(downloads.chapters, hasLength(1));
    await downloads.close();
    downloads = await create();
    expect(downloads.tasks, isEmpty);
    expect(downloads.chapters, hasLength(1));
    final offlineDirectory = downloads.directory(comic.identity);
    await offlineDirectory.loadAll();
    expect(offlineDirectory.hasGroups, isTrue);
    expect(offlineDirectory.groups, {'volume-1': '第一卷'});
    expect(offlineDirectory.groupItems('volume-1').single.id, first.id);
    load = (_, _) async => throw StateError('source removed');
    expect(
      await (await downloads.chapter(comic.identity, first.id)).readPage(2),
      [1],
    );
  });

  // 保留理由：发布记录与删除任务必须原子提交，否则会丢失任务或留下虚假完成记录。
  // 成本：SQLite 触发器注入真实事务失败，三页 fake 数据；验证重试不重下。
  test('failed publication rolls back the local record and retries without redownloading', () async {
    await db.customStatement('''
      CREATE TRIGGER reject_publish BEFORE DELETE ON download_tasks
      BEGIN SELECT RAISE(ABORT, 'publication failed'); END;
    ''');
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    await downloads.idle;
    expect(downloads.tasks.single.state, DownloadState.failed);
    expect(downloads.tasks.single.completed, 3);
    expect(downloads.chapters, isEmpty);
    expect(await DownloadsRepository(db).chapters(), isEmpty);
    expect(await DownloadsRepository(db).tasks(), hasLength(1));
    await db.customStatement('DROP TRIGGER reject_publish');
    reads.clear();
    await downloads.resume();
    await downloads.idle;
    expect(reads, isEmpty);
    expect(downloads.tasks, isEmpty);
    expect(downloads.chapters, hasLength(1));
  });
}
