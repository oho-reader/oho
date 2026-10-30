import 'dart:async';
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
  TestChapter(this.title, this.pageCount, this.read);
  @override
  final String title;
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
const first = ComicChapter(id: '../first', title: 'First', order: 1);
const second = ComicChapter(id: 'second', title: 'Second', order: 2);

Future<void> until(bool Function() check) async {
  for (var i = 0; i < 500; i++) {
    if (check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('condition did not settle');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase db;
  late DownloadService downloads;
  late Future<ReadingChapter> Function(ComicIdentity, String) load;
  final reads = <String>[];
  Future<void> validate(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.first == 0) {
      throw const FormatException('bad image');
    }
  }

  Future<DownloadService> create() async {
    final result = DownloadService(
      DownloadsModel(DownloadsRepository(db)),
      Directory('${directory.path}/pages'),
      loadChapter: (identity, chapter) => load(identity, chapter),
      validateImage: validate,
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
    load = (_, id) async => TestChapter(id, 3, (index) async {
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

  test(
    'publishes only whole chapters, bounds concurrency, sorts and deduplicates',
    () async {
      final gate = Completer<Uint8List>();
      var active = 0;
      var maxActive = 0;
      load = (_, id) async => TestChapter(id, 3, (index) async {
        active++;
        if (active > maxActive) maxActive = active;
        reads.add('$id:$index');
        final bytes = id == first.id && index == 2
            ? await gate.future
            : Uint8List.fromList([1]);
        active--;
        return bytes;
      });
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [second, first, first]);
      await until(() => downloads.tasks.first.completed == 2);
      expect(downloads.chapters, isEmpty);
      expect((await DownloadsRepository(db).chapters()), isEmpty);
      await expectLater(
        downloads.chapter(comic.identity, first.id),
        throwsStateError,
      );
      expect(reads.first, '${first.id}:0');
      gate.complete(Uint8List.fromList([1]));
      await downloads.idle;
      expect(maxActive, lessThanOrEqualTo(2));
      expect(downloads.chapters, hasLength(2));
      expect(downloads.tasks, isEmpty);
      expect((await DownloadsRepository(db).tasks()), isEmpty);
      expect((await downloads.chapter(comic.identity, first.id)).pageCount, 3);
      expect(
        (await ComicsService(
          downloads: downloads,
        ).chapter(comic.identity, first.id)).pageCount,
        3,
      );
      expect(await ComicsService(downloads: downloads).thumbnail(comic), [1]);
      await downloads.enqueue(comic, [first]);
      expect(downloads.tasks, isEmpty);
      expect(
        downloads.chapters.every(
          (c) => RegExp(r'^[a-f0-9]{32}$').hasMatch(c.id),
        ),
        isTrue,
      );
    },
  );

  test('queue survives database reopen, startup is paused, completed pages are reused', () async {
    load = (_, id) async => TestChapter(id, 3, (index) async {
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
    load = (_, id) async => TestChapter(id, 3, (index) async {
      reads.add('$id:$index');
      return Uint8List.fromList([1]);
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.idle;
    expect(reads, isEmpty);
    expect(downloads.tasks.single.state, DownloadState.paused);
    expect(downloads.tasks.single.completed, 2);
    await downloads.resume();
    await downloads.idle;
    expect(reads, ['${first.id}:2']);
    expect(downloads.chapters, hasLength(1));
    await downloads.close();
    downloads = await create();
    expect(downloads.tasks, isEmpty);
    expect(downloads.chapters, hasLength(1));
    load = (_, _) async => throw StateError('source removed');
    expect(
      await (await downloads.chapter(comic.identity, first.id)).readPage(2),
      [1],
    );
  });

  test(
    'pause discards late network results; cancel cleans private checkpoints',
    () async {
      final gate = Completer<Uint8List>();
      load = (_, id) async => TestChapter(id, 1, (_) {
        reads.add(id);
        return gate.future;
      });
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await until(() => reads.isNotEmpty);
      final id = downloads.tasks.single.id;
      await downloads.pause(id);
      gate.complete(Uint8List.fromList([1]));
      await downloads.idle;
      expect(downloads.chapters, isEmpty);
      expect(downloads.tasks.single.completed, 0);
      await downloads.cancel(id);
      expect(downloads.tasks, isEmpty);
      expect(await Directory('${directory.path}/pages/$id').exists(), isFalse);
      expect(await DownloadsRepository(db).tasks(), isEmpty);
    },
  );

  test(
    'cancel during image request cannot recreate files or publish',
    () async {
      final gate = Completer<Uint8List>();
      load = (_, id) async => TestChapter(id, 1, (_) {
        reads.add(id);
        return gate.future;
      });
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await until(() => reads.isNotEmpty);
      final id = downloads.tasks.single.id;
      await downloads.cancel(id);
      gate.complete(Uint8List.fromList([1]));
      await downloads.idle;
      expect(downloads.chapters, isEmpty);
      expect(await Directory('${directory.path}/pages/$id').exists(), isFalse);
    },
  );

  test(
    'Wi-Fi policy is persisted; network waits resume but manual pauses do not',
    () async {
      expect(downloads.wifiOnly, isTrue);
      downloads.updateNetwork(connected: true, wifi: false);
      await downloads.enqueue(comic, [first, second]);
      await downloads.idle;
      expect(reads, isEmpty);
      await downloads.pause(downloads.tasks.last.id);
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.idle;
      expect(downloads.chapters.single.chapter.id, first.id);
      expect(downloads.tasks.single.state, DownloadState.paused);
      downloads.updateNetwork(connected: true, wifi: false);
      await downloads.resume();
      await downloads.idle;
      expect(downloads.tasks, hasLength(1));
      await downloads.setWifiOnly(false);
      await downloads.idle;
      expect(downloads.chapters, hasLength(2));
      await downloads.close();
      downloads = await create();
      expect(downloads.wifiOnly, isFalse);
    },
  );

  test(
    'network change during a request prevents committing the late image',
    () async {
      final gate = Completer<Uint8List>();
      var firstRequest = true;
      load = (_, id) async => TestChapter(id, 1, (_) async {
        reads.add(id);
        if (firstRequest) {
          firstRequest = false;
          return gate.future;
        }
        return Uint8List.fromList([1]);
      });
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await until(() => reads.isNotEmpty);
      downloads.updateNetwork(connected: true, wifi: false);
      gate.complete(Uint8List.fromList([1]));
      await downloads.idle;
      expect(downloads.tasks.single.completed, 0);
      expect(downloads.tasks.single.state, DownloadState.queued);
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.idle;
      expect(downloads.chapters, hasLength(1));
    },
  );

  test(
    'failed chapter retries twice, preserves checkpoints and continues queue',
    () async {
      load = (_, id) async => TestChapter(id, 3, (index) async {
        reads.add('$id:$index');
        if (id == first.id && index == 2) return Uint8List.fromList([0]);
        return Uint8List.fromList([1]);
      });
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first, second]);
      await downloads.idle;
      expect(reads.where((r) => r == '${first.id}:2'), hasLength(3));
      expect(downloads.tasks.single.state, DownloadState.failed);
      expect(downloads.tasks.single.completed, 2);
      expect(downloads.tasks.single.error, contains('bad image'));
      expect(downloads.chapters.single.chapter.id, second.id);
      await downloads.cancelSource('source');
      expect(downloads.tasks, isEmpty);
      expect(downloads.chapters, hasLength(1));
    },
  );

  test(
    'disk full pauses the entire queue without deleting downloaded chapters',
    () async {
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await downloads.idle;
      load = (_, id) async => TestChapter(id, 1, (_) async {
        throw const FileSystemException(
          'disk full',
          '',
          OSError('no space', 28),
        );
      });
      await downloads.enqueue(comic, [second]);
      await downloads.idle;
      expect(downloads.error, contains('空间不足'));
      expect(downloads.tasks.single.state, DownloadState.paused);
      expect(downloads.chapters, hasLength(1));
    },
  );

  test(
    'chapter corruption blocks offline reading; deletion never touches tasks',
    () async {
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, [first]);
      await downloads.idle;
      downloads.updateNetwork(connected: false, wifi: false);
      await downloads.enqueue(comic, [second]);
      final id = downloads.chapters.single.id;
      await File('${directory.path}/pages/$id/2.page').delete();
      await expectLater(
        downloads.chapter(comic.identity, first.id),
        throwsStateError,
      );
      await downloads.deleteChapters({id});
      expect(downloads.chapters, isEmpty);
      expect(downloads.tasks.single.content.chapter.id, second.id);
      expect(await Directory('${directory.path}/pages/$id').exists(), isFalse);
    },
  );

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

  test('changed page count discards old checkpoints before resuming', () async {
    load = (_, id) async => TestChapter(id, 3, (i) async {
      if (i == 2) throw StateError('stop');
      return Uint8List.fromList([1]);
    });
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [first]);
    await downloads.idle;
    reads.clear();
    load = (_, id) async => TestChapter(id, 2, (i) async {
      reads.add('$i');
      return Uint8List.fromList([2]);
    });
    await downloads.resume();
    await downloads.idle;
    expect(reads, ['0', '1']);
    expect(downloads.chapters.single.pageCount, 2);
  });
}
