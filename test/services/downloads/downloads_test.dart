import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:oho/ui/shared/comic_cover.dart';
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
  late Future<Uint8List?> Function(ComicSummary) loadCover;
  int coverRequests = 0;
  int validations = 0;

  Future<DownloadService> create() async {
    final result = DownloadService(
      DownloadsModel(DownloadsRepository(db)),
      Directory('${directory.path}/pages'),
      loadChapter: (identity, chapter) => load(identity, chapter),
      loadCover: (comic) {
        coverRequests++;
        return loadCover(comic);
      },
      validateImage: (bytes) async {
        validations++;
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
    coverRequests = 0;
    validations = 0;
    loadCover = (_) async => Uint8List.fromList([99]);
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

  // Offline data lifecycle and lazy page failures must not depend on sources.
  test(
    'opening is metadata-only and missing or damaged pages fail on demand',
    () async {
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await downloads.idle;
      final saved = downloads.chapters.single;
      await File('${directory.path}/pages/${saved.id}/0.page').delete();
      await File('${directory.path}/pages/${saved.id}/1.page')
          .writeAsBytes([0]);
      validations = 0;
      reads.clear();
      load = (_, _) async => throw StateError('Must remain offline');
      final chapter = await downloads.chapter(comic.identity, first.id);
      expect(validations, 0);
      expect(reads, isEmpty);
      await expectLater(
        chapter.readPage(0),
        throwsA(isA<FileSystemException>()),
      );
      expect(await chapter.readPage(1), [0]);
      expect(await chapter.readPage(2), [3]);
      expect(validations, 0);
    },
  );

  test('website cover is shared, durable, offline and removed only with its last owner', () async {
    const second = ComicChapter(id: 'second', title: 'Second', order: 2);
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first, second]);
    await downloads.idle;
    expect(coverRequests, 1);
    final original = downloads.chapters.first;
    final bytes = await downloads.cover(original);
    expect(bytes, [99]); // Not page zero, whose bytes are [1].
    expect(
      identical(await downloads.cover(downloads.chapters.last), bytes),
      true,
    );
    final coverFolder = Directory('${directory.path}/pages/covers');
    expect(await coverFolder.list().length, 1);
    await File('${coverFolder.path}/orphan').writeAsBytes([88]);
    await File('${coverFolder.path}/interrupted.pending').writeAsBytes([88]);
    await downloads.close();
    loadCover = (_) async => throw StateError('Source removed');
    load = (_, _) async => throw StateError('Source removed');
    downloads = await create();
    final catalog = ComicsService(downloads: downloads);
    final restored = await catalog.thumbnail(comic);
    expect(await coverFolder.list().length, 1);
    expect(restored, [99]);
    expect(identical(catalog.cachedThumbnail(comic), restored), true);
    expect(identical(await catalog.thumbnail(comic), restored), true);
    expect(coverRequests, 1);
    await downloads.deleteChapters({original.id});
    expect(await downloads.cover(downloads.chapters.single), [99]);
    expect(await coverFolder.list().length, 1);
    await downloads.deleteChapters({downloads.chapters.single.id});
    expect(await coverFolder.list().length, 0);
    expect(downloads.cachedCover(comic.identity), isNull);
  });

  test('expiring or clearing online cache never expires or refetches offline covers', () async {
    var now = DateTime(2026);
    final cacheDirectory = Directory('${directory.path}/online-cache');
    final cache = ComicCache(directory: cacheDirectory, now: () => now);
    await cache.initialize();
    cache.retain({comic.identity.key});
    await cache.cover(comic, '', () async => Uint8List.fromList([7]));
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    await downloads.idle;
    final catalog = ComicsService(downloads: downloads, cache: cache);
    now = now.add(const Duration(days: 30));
    expect(cache.peekCover(comic, ''), isNull);
    loadCover = (_) async => throw StateError('Must not fetch expired artwork');
    expect(await catalog.thumbnail(comic), [99]);
    await cache.close();
    await cacheDirectory.delete(recursive: true);
    await downloads.close();
    downloads = await create();
    expect(await ComicsService(downloads: downloads).thumbnail(comic), [99]);
    expect(coverRequests, 1);
  });

  test('cover failure retries; missing artwork stays unavailable without reading body pages', () async {
    loadCover = (_) async => throw StateError('cover unavailable');
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    await downloads.idle;
    expect(downloads.chapters, isEmpty);
    expect(downloads.tasks.single.state, DownloadState.failed);
    expect(reads, isEmpty);
    loadCover = (_) async => null;
    await downloads.resume();
    await downloads.idle;
    expect(downloads.tasks, isEmpty);
    final content = downloads.chapters.single;
    await File('${directory.path}/pages/${content.id}/0.page').delete();
    expect(await downloads.cover(content), isNull);
    await downloads.close();
    loadCover = (_) async => throw StateError('Must remain offline');
    downloads = await create();
    expect(await ComicsService(downloads: downloads).thumbnail(comic), isNull);
    expect(coverRequests, 2);
  });

  test(
    'cancel during cover fetch cannot publish or leave an orphan cover',
    () async {
      final started = Completer<void>();
      final pending = Completer<Uint8List?>();
      loadCover = (_) {
        started.complete();
        return pending.future;
      };
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await started.future;
      await downloads.cancel(downloads.tasks.single.id);
      pending.complete(Uint8List.fromList([99]));
      await downloads.idle;
      expect(downloads.tasks, isEmpty);
      expect(downloads.chapters, isEmpty);
      expect(
        await Directory('${directory.path}/pages/covers').list().length,
        0,
      );
    },
  );

  testWidgets(
    'downloaded cover keeps its image key and rendered frame on tab reentry',
    (tester) async {
      await tester.runAsync(() async {
        final png = img.encodePng(img.Image(width: 1200, height: 1800));
        loadCover = (_) async => png;
        downloads.updateNetwork(connected: true, wifi: true);
        await downloads.enqueue(comic, [first]);
        await downloads.idle;
        final catalog = ComicsService(downloads: downloads);
        Widget view(bool active) => MaterialApp(
          home: TickerMode(
            enabled: active,
            child: Scaffold(
              body: ComicThumbnail(content: catalog, summary: comic),
            ),
          ),
        );
        await tester.pumpWidget(view(true));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        final image = tester.widget<ComicCover>(find.byType(ComicCover)).image;
        expect(image, isNotNull);
        await tester.pumpWidget(view(false));
        await tester.pumpAndSettle();
        await tester.pumpWidget(view(true));
        for (var frame = 0; frame < 10; frame++) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
          await tester.pump();
          expect(
            tester.widget<ComicCover>(find.byType(ComicCover)).image,
            image,
          );
          expect(find.byType(RawImage), findsOneWidget);
          expect(
            tester.widget<RawImage>(find.byType(RawImage)).image,
            isNotNull,
          );
        }
        expect(coverRequests, 1);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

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
