import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/models/sources/api.dart' show SourceException;
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:oho/ui/shared/comic_cover.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class TestChapter implements ReadingChapter {
  TestChapter(this.read, {this.pageCount = 3});
  @override
  String get title => 'Chapter';
  @override
  final int pageCount;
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
  late Future<void> Function(Duration) retryDelay;

  Future<DownloadService> create() async {
    final result = DownloadService(
      DownloadsModel(DownloadsRepository(db)),
      Directory('${directory.path}/pages'),
      loadChapter: (identity, chapter) => load(identity, chapter),
      loadCover: (comic) {
        coverRequests++;
        return loadCover(comic);
      },
      retryDelay: (duration) => retryDelay(duration),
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
    retryDelay = (_) async {};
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

  Future<void> until(bool Function() condition) async {
    await (() async {
      while (!condition()) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    })().timeout(const Duration(seconds: 5));
  }

  // Scheduling changes risk excess requests and writes from invalid revisions.
  // All pages and retry delays below are controlled fakes, with no JS engine.
  test('concurrency defaults, bounds and preference survive restart', () async {
    expect(downloads.concurrency, 4);
    await expectLater(downloads.setConcurrency(0), throwsRangeError);
    await expectLater(downloads.setConcurrency(7), throwsRangeError);
    expect(downloads.concurrency, 4);
    await downloads.setConcurrency(6);
    await downloads.close();
    downloads = await create();
    expect(downloads.concurrency, 6);
  });

  test(
    'completed pages refill slots without waiting for a slow page',
    () async {
      final gates = List.generate(7, (_) => Completer<Uint8List>());
      final started = <int>[];
      var active = 0;
      var peak = 0;
      load = (_, _) async => TestChapter((index) async {
        started.add(index);
        active++;
        if (active > peak) peak = active;
        try {
          return await gates[index].future;
        } finally {
          active--;
        }
      }, pageCount: gates.length);
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      try {
        await until(() => started.length == 4);
        expect(started, [0, 1, 2, 3]);
        gates[1].complete(Uint8List.fromList([1]));
        await until(() => started.contains(4));
        expect(gates[0].isCompleted, false);
        expect(peak, 4);
      } finally {
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete(Uint8List.fromList([1]));
        }
      }
      await downloads.idle;
      expect(peak, 4);
      expect(downloads.chapters.single.pageCount, 7);
    },
  );

  test(
    'changing concurrency refills immediately and drains excess work',
    () async {
      await downloads.setConcurrency(2);
      final gates = List.generate(6, (_) => Completer<Uint8List>());
      final started = <int>[];
      load = (_, _) async => TestChapter((index) {
        started.add(index);
        return gates[index].future;
      }, pageCount: gates.length);
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      try {
        await until(() => started.length == 2);
        await downloads.setConcurrency(4);
        await until(() => started.length == 4);
        await downloads.setConcurrency(1);
        for (var i = 1; i < 4; i++) {
          gates[i].complete(Uint8List.fromList([1]));
        }
        await until(() => downloads.tasks.single.completed == 3);
        expect(started, [0, 1, 2, 3]);
        gates[0].complete(Uint8List.fromList([1]));
        await until(() => started.contains(4));
        expect(started, [0, 1, 2, 3, 4]);
      } finally {
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete(Uint8List.fromList([1]));
        }
      }
      await downloads.idle;
      expect(downloads.chapters, hasLength(1));
    },
  );

  test('retry backoff releases its slot for other pages', () async {
    await downloads.setConcurrency(1);
    final delay = Completer<void>();
    final durations = <Duration>[];
    retryDelay = (duration) {
      durations.add(duration);
      return delay.future;
    };
    var attempts = 0;
    load = (_, _) async => TestChapter((index) async {
      if (index == 0 && ++attempts == 1) {
        throw TimeoutException('temporary');
      }
      return Uint8List.fromList([1]);
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    try {
      await until(() => downloads.tasks.single.completed == 2);
      expect(attempts, 1);
      expect(durations.single.inMilliseconds, inInclusiveRange(1000, 1250));
    } finally {
      delay.complete();
    }
    await downloads.idle;
    expect(attempts, 2);
    expect(downloads.chapters, hasLength(1));
  });

  test('three transient attempts fail the chapter but not the queue', () async {
    final durations = <Duration>[];
    retryDelay = (duration) async => durations.add(duration);
    var attempts = 0;
    load = (_, id) async => TestChapter((index) async {
      if (id == first.id && index == 0) {
        attempts++;
        throw const SourceException('busy', 'temporary');
      }
      return Uint8List.fromList([1]);
    });
    const second = ComicChapter(id: 'second', title: 'Second', order: 2);
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first, second]);
    await downloads.idle;
    expect(attempts, 3);
    expect(durations, hasLength(2));
    expect(durations[0].inMilliseconds, inInclusiveRange(1000, 1250));
    expect(durations[1].inMilliseconds, inInclusiveRange(2000, 2250));
    expect(downloads.tasks.single.state, DownloadState.failed);
    expect(downloads.tasks.single.completed, 2);
    expect(downloads.chapters.single.chapter.id, second.id);
  });

  test(
    'invalid images are permanent failures without automatic retry',
    () async {
      final durations = <Duration>[];
      retryDelay = (duration) async => durations.add(duration);
      var attempts = 0;
      load = (_, _) async => TestChapter((index) async {
        if (index == 0) attempts++;
        return Uint8List.fromList([0]);
      });
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await downloads.idle;
      expect(attempts, 1);
      expect(durations, isEmpty);
      expect(downloads.tasks.single.state, DownloadState.failed);
      expect(downloads.tasks.single.completed, 0);
    },
  );

  test('cancel during backoff discards retries and late results', () async {
    final delay = Completer<void>();
    final waiting = Completer<void>();
    retryDelay = (_) {
      waiting.complete();
      return delay.future;
    };
    var attempts = 0;
    load = (_, _) async => TestChapter((index) async {
      attempts++;
      if (index == 0) throw const SourceException('networkError', 'offline');
      return Uint8List.fromList([1]);
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    try {
      await waiting.future.timeout(const Duration(seconds: 5));
      await downloads.cancel(downloads.tasks.single.id);
      await downloads.idle.timeout(const Duration(seconds: 5));
      expect(delay.isCompleted, false);
    } finally {
      delay.complete();
    }
    await downloads.idle;
    expect(attempts, 3);
    expect(downloads.tasks, isEmpty);
    expect(downloads.chapters, isEmpty);
    expect(await Directory('${directory.path}/pages').list().length, 1);
  });

  test(
    'permanent failure abandons other backoffs before the next chapter',
    () async {
      final delay = Completer<void>();
      final waiting = Completer<void>();
      retryDelay = (_) {
        waiting.complete();
        return delay.future;
      };
      load = (_, id) async => TestChapter((index) async {
        if (id == first.id && index == 0) {
          throw TimeoutException('temporary');
        }
        if (id == first.id && index == 1) {
          await waiting.future;
          throw const FormatException('permanent');
        }
        return Uint8List.fromList([1]);
      });
      const second = ComicChapter(id: 'second', title: 'Second', order: 2);
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first, second]);
      try {
        await downloads.idle.timeout(const Duration(seconds: 5));
        expect(delay.isCompleted, false);
        expect(downloads.tasks.single.state, DownloadState.failed);
        expect(downloads.chapters.single.chapter.id, second.id);
      } finally {
        delay.complete();
      }
    },
  );

  test('pause discards in-flight pages and resume reuses the queue', () async {
    await downloads.setConcurrency(2);
    final gate = Completer<Uint8List>();
    final started = <int>[];
    load = (_, _) async => TestChapter((index) {
      started.add(index);
      return gate.future;
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    try {
      await until(() => started.length == 2);
      await downloads.pause();
    } finally {
      gate.complete(Uint8List.fromList([1]));
    }
    await downloads.idle;
    expect(started, [0, 1]);
    expect(downloads.tasks.single.state, DownloadState.paused);
    expect(downloads.tasks.single.completed, 0);
    await downloads.resume();
    await downloads.idle;
    expect(started, [0, 1, 0, 1, 2]);
    expect(downloads.chapters, hasLength(1));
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
