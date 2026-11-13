import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/download_queue.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/downloads_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

import '../../helpers/memory_preferences.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'comic', title: 'Comic');

/// Fault at the OS boundary; database and repository behavior stay real.
class _BlockedDirectory extends Fake implements Directory {
  @override
  Future<bool> exists() async => true;

  @override
  Future<Directory> delete({bool recursive = false}) async =>
      throw const FileSystemException('File is in use');
}

class _Chapter implements ChapterContent {
  _Chapter(this.read);
  final Future<Uint8List> Function() read;
  @override
  int get pageCount => 1;
  @override
  String get title => 'Chapter';
  @override
  Future<Uint8List> readPage(int index) => read();
}

class _Sources implements SourceRepository {
  final requested = <String>[];
  final pageReads = <String>[];
  Future<Uint8List> Function(String)? read;
  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    requested.add(chapterId);
    return _Chapter(() async {
      pageReads.add(chapterId);
      return read == null ? Uint8List.fromList([1]) : await read!(chapterId);
    });
  }

  @override
  Future<Uint8List?> cover(ComicSummary comic) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Condition did not become true');
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late _Sources sources;
  late DownloadRepository repository;
  late MemoryPreferences preferences;

  DownloadRepository createRepository() => DownloadRepository(
    DownloadQueue(DownloadsStore(database), preferences: preferences),
    directory,
    sources: sources,
    validateImage: (_) async {},
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('download-transitions-');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    sources = _Sources();
    preferences = MemoryPreferences();
    await preferences.setBool(DownloadQueue.wifiKey, false);
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
  });

  tearDown(() async {
    await repository.close();
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> enqueue(List<String> ids) => repository.enqueue(_comic, [
    for (var i = 0; i < ids.length; i++)
      ChapterInfo(id: ids[i], title: ids[i], order: i),
  ]);

  test(
    'completed chapters stay in their batch across restart and controls',
    () async {
      await enqueue(['one', 'two']);
      sources.read = (id) async {
        if (id == 'two') throw StateError('Retry later');
        return Uint8List.fromList([1]);
      };
      repository.updateNetwork(connected: true, wifi: true);
      await repository.idle;
      expect(repository.tasks.map((task) => task.state), [
        DownloadState.completed,
        DownloadState.failed,
      ]);
      final completed = repository.tasks.first;
      expect(completed.completed, 1);
      expect(repository.chapters.single.chapter.id, 'one');
      expect(repository.pending(_comic.identity, 'one'), isFalse);
      await repository.cancel(completed.id);
      expect(repository.tasks.length, 2);
      expect(await repository.thumbnail(completed.content, 0), [1]);
      await repository.pause();
      expect(completed.state, DownloadState.completed);
      await repository.close();
      repository = createRepository();
      await repository.initialize(monitorNetwork: false);
      expect(repository.tasks.map((task) => task.state), [
        DownloadState.completed,
        DownloadState.paused,
      ]);
      expect(repository.tasks.first.completed, 1);
      await enqueue(['one']);
      expect(repository.tasks.length, 2);
      sources.read = (_) async => Uint8List.fromList([1]);
      sources.requested.clear();
      sources.pageReads.clear();
      await repository.resume();
      repository.updateNetwork(connected: true, wifi: true);
      await repository.idle;
      expect(sources.requested, ['two']);
      expect(sources.pageReads, ['two']);
      expect(repository.tasks, isEmpty);
      expect(await DownloadsStore(database).tasks(), isEmpty);
      expect(repository.chapters.length, 2);
    },
  );

  test('cancelling the remaining chapter clears batch rows but keeps completed files', () async {
    await enqueue(['one', 'two']);
    sources.read = (id) async {
      if (id == 'two') throw StateError('Retry later');
      return Uint8List.fromList([1]);
    };
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    final completed = repository.tasks.first;
    await repository.cancel(repository.tasks.last.id);
    expect(repository.tasks, isEmpty);
    expect(await DownloadsStore(database).tasks(), isEmpty);
    expect(repository.chapters.single.id, completed.id);
    expect(await repository.thumbnail(completed.content, 0), [1]);
    await repository.close();
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
    expect(repository.tasks, isEmpty);
    expect(repository.chapters.single.id, completed.id);
  });

  for (final published in [false, true]) {
    test(
      'failed cleanup is observable and retried after restart (published=$published)',
      () async {
        await enqueue(['one']);
        final task = repository.tasks.single;
        final folder = Directory('${directory.path}/${task.id}');
        if (published) {
          repository.updateNetwork(connected: true, wifi: true);
          await repository.idle;
        } else {
          await folder.create();
          await File('${folder.path}/0.page').writeAsBytes([1]);
        }
        var notified = false;
        void listener() {
          notified = repository.tasks.isEmpty && repository.chapters.isEmpty;
        }

        repository.addListener(listener);
        await expectLater(
          IOOverrides.runZoned(
            () => published
                ? repository.deleteChapters({task.id})
                : repository.cancel(task.id),
            createDirectory: (path) {
              expect(
                path.replaceAll(r'\', '/'),
                folder.path.replaceAll(r'\', '/'),
              );
              return _BlockedDirectory();
            },
          ),
          throwsA(isA<FileSystemException>()),
        );
        repository.removeListener(listener);
        expect(notified, isTrue);
        expect(repository.tasks, isEmpty);
        expect(repository.chapters, isEmpty);
        expect(await folder.exists(), isTrue);
        await repository.close();
        repository = createRepository();
        await repository.initialize(monitorNetwork: false);
        expect(await folder.exists(), isFalse);
        expect(repository.tasks, isEmpty);
        expect(repository.chapters, isEmpty);
      },
    );
  }

  for (final phase in ['retain', 'clear batch']) {
    test(
      'rejected $phase rolls publication and queue state back together',
      () async {
        await enqueue(['one', 'two']);
        await database.customStatement(
          phase == 'retain'
              ? "CREATE TRIGGER reject_completion BEFORE UPDATE ON download_tasks "
                    "WHEN NEW.state = 'completed' "
                    "BEGIN SELECT RAISE(ABORT, 'Rejected completion'); END"
              : "CREATE TRIGGER reject_completion BEFORE DELETE ON download_tasks "
                    "BEGIN SELECT RAISE(ABORT, 'Rejected batch removal'); END",
        );
        repository.updateNetwork(connected: true, wifi: true);
        await repository.idle;
        expect(repository.error, contains('存储异常'));
        expect(
          repository.tasks.any(
            (task) => task.state == DownloadState.downloading,
          ),
          isFalse,
        );
        expect(repository.tasks.length, 2);
        expect(repository.chapters.length, phase == 'retain' ? 0 : 1);
        expect(
          (await DownloadsStore(database).chapters()).length,
          phase == 'retain' ? 0 : 1,
        );
        expect(
          repository.tasks.first.state,
          phase == 'retain' ? DownloadState.queued : DownloadState.completed,
        );
        expect((await DownloadsStore(database).tasks()).length, 2);
        await database.customStatement('DROP TRIGGER reject_completion');
        await repository.resume();
        await repository.idle;
        expect(repository.tasks, isEmpty);
        expect(repository.chapters.length, 2);
      },
    );
  }

  test('a rejected pause does not invalidate active work', () async {
    await enqueue(['one']);
    final page = Completer<Uint8List>();
    sources.read = (_) => page.future;
    repository.updateNetwork(connected: true, wifi: true);
    await _until(() => repository.tasks.single.content.pageCount == 1);
    final task = repository.tasks.single;
    await database.customStatement(
      "CREATE TRIGGER reject_pause BEFORE UPDATE ON download_tasks "
      "WHEN NEW.state = 'paused' "
      "BEGIN SELECT RAISE(ABORT, 'Rejected pause'); END",
    );

    await expectLater(repository.pause(task.id), throwsA(anything));
    expect(task.state, DownloadState.downloading);
    page.complete(Uint8List.fromList([1]));
    await repository.idle;
    expect(repository.error, isNull);
    expect(repository.tasks, isEmpty);
    expect(repository.chapters.single.chapter.id, 'one');
  });

  for (final scope in ['queue', 'comic']) {
    test('rejected $scope pause leaves every task unchanged', () async {
      await enqueue(['one', 'two']);
      final tasks = repository.tasks;
      var notifications = 0;
      repository.addListener(() => notifications++);
      await database.customStatement(
        "CREATE TRIGGER reject_second BEFORE UPDATE ON download_tasks "
        "WHEN NEW.id = '${tasks.last.id}' AND NEW.state = 'paused' "
        "BEGIN SELECT RAISE(ABORT, 'Rejected second pause'); END",
      );

      await expectLater(
        scope == 'queue'
            ? repository.pause()
            : repository.controlComic(_comic.identity, pause: true),
        throwsA(anything),
      );
      expect(tasks.map((task) => task.state), [
        DownloadState.queued,
        DownloadState.queued,
      ]);
      expect(notifications, 0);
      expect(repository.error, isNull);
    });
  }

  test('rejected bulk resume preserves errors across restart', () async {
    await enqueue(['one', 'two']);
    sources.read = (_) async => throw StateError('Source failure');
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    repository.updateNetwork(connected: false, wifi: false);
    final tasks = repository.tasks;
    expect(tasks.every((task) => task.state == DownloadState.failed), isTrue);
    await database.customStatement(
      "CREATE TRIGGER reject_resume BEFORE UPDATE ON download_tasks "
      "WHEN NEW.id = '${tasks.last.id}' AND NEW.state = 'queued' "
      "BEGIN SELECT RAISE(ABORT, 'Rejected resume'); END",
    );

    await expectLater(repository.resume(), throwsA(anything));
    expect(tasks.every((task) => task.state == DownloadState.failed), isTrue);
    expect(
      tasks.every((task) => task.error!.contains('Source failure')),
      isTrue,
    );
    await repository.close();
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
    expect(repository.tasks.length, 2);
    expect(
      repository.tasks.every((task) => task.error!.contains('Source failure')),
      isTrue,
    );
  });

  test(
    'disk exhaustion stops work even when its bulk pause cannot be saved',
    () async {
      await enqueue(['one', 'two']);
      final tasks = repository.tasks;
      sources.read = (_) async => throw const FileSystemException(
        'No space',
        '',
        OSError('Disk full', 28),
      );
      await database.customStatement(
        "CREATE TRIGGER reject_disk_pause BEFORE UPDATE ON download_tasks "
        "WHEN NEW.id = '${tasks.last.id}' AND NEW.state = 'paused' "
        "BEGIN SELECT RAISE(ABORT, 'Cannot save pause'); END",
      );

      repository.updateNetwork(connected: true, wifi: true);
      await repository.idle;
      expect(repository.error, contains('存储空间不足'));
      expect(tasks.map((task) => task.state), [
        DownloadState.queued,
        DownloadState.queued,
      ]);
      expect(sources.requested, ['one', 'two']);
      expect(sources.pageReads, ['one']);
      await database.customStatement('DROP TRIGGER reject_disk_pause');
      repository.updateNetwork(connected: true, wifi: true);
      await repository.idle;
      expect(sources.requested, ['one', 'two']);
      expect(sources.pageReads, ['one']);
      sources.read = (_) async => Uint8List.fromList([1]);
      await repository.resume();
      await repository.idle;
      expect(repository.tasks, isEmpty);
      expect(repository.chapters.length, 2);
    },
  );

  for (final phase in ['metadata', 'publication']) {
    test(
      'rejected $phase stops dispatch and preserves reusable checkpoints',
      () async {
        await enqueue(['one', 'two']);
        final task = repository.tasks.first;
        var pageReads = 0;
        sources.read = (_) async {
          pageReads++;
          return Uint8List.fromList([1]);
        };
        await database.customStatement(
          phase == 'metadata'
              ? "CREATE TRIGGER reject_write BEFORE UPDATE ON download_tasks "
                    "WHEN NEW.page_count = 1 "
                    "BEGIN SELECT RAISE(ABORT, 'Rejected metadata'); END"
              : "CREATE TRIGGER reject_write BEFORE INSERT ON downloaded_chapters "
                    "BEGIN SELECT RAISE(ABORT, 'Rejected publication'); END",
        );
        repository.updateNetwork(connected: true, wifi: true);
        await repository.idle;

        expect(task.state, DownloadState.queued);
        expect(task.error, contains('存储异常'));
        expect(task.content.pageCount, phase == 'metadata' ? 0 : 1);
        expect(task.completed, phase == 'metadata' ? 0 : 1);
        expect(repository.error, isNotNull);
        expect(repository.chapters, isEmpty);
        final expectedRequests = phase == 'metadata' ? ['one'] : ['one', 'two'];
        expect(sources.requested, expectedRequests);
        expect(pageReads, phase == 'metadata' ? 0 : 1);
        await database.customStatement('DROP TRIGGER reject_write');
        repository.updateNetwork(connected: true, wifi: true);
        await repository.idle;
        expect(sources.requested, expectedRequests);
        expect(pageReads, phase == 'metadata' ? 0 : 1);

        await repository.resume();
        await repository.idle;
        expect(repository.tasks, isEmpty);
        expect(repository.chapters.length, 2);
        expect(pageReads, 2);
      },
    );
  }

  test('resuming an absent task cannot release a stopped queue', () async {
    await enqueue(['one']);
    await database.customStatement(
      "CREATE TRIGGER reject_start BEFORE UPDATE ON download_tasks "
      "WHEN NEW.state = 'downloading' "
      "BEGIN SELECT RAISE(ABORT, 'Rejected start'); END",
    );
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    final error = repository.error;
    expect(error, isNotNull);
    await database.customStatement('DROP TRIGGER reject_start');

    await repository.resume('missing');
    await repository.idle;
    expect(repository.error, error);
    expect(sources.requested, isEmpty);
  });

  test('manual recovery does not strand an interrupted active task', () async {
    await enqueue(['one', 'two']);
    await database.customStatement(
      "CREATE TRIGGER reject_metadata BEFORE UPDATE ON download_tasks "
      "WHEN NEW.page_count = 1 "
      "BEGIN SELECT RAISE(ABORT, 'Rejected metadata'); END",
    );
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    expect(repository.tasks.first.state, DownloadState.queued);
    expect(repository.error, isNotNull);
    await database.customStatement('DROP TRIGGER reject_metadata');

    await repository.resume(repository.tasks.last.id);
    await repository.idle;
    expect(repository.error, isNull);
    expect(repository.tasks, isEmpty);
    expect(repository.chapters.length, 2);
  });

  test('restart does not expose an uncommitted paused task', () async {
    await enqueue(['one']);
    await repository.close();
    await database.customStatement(
      "CREATE TRIGGER reject_restore BEFORE UPDATE ON download_tasks "
      "WHEN NEW.state = 'paused' "
      "BEGIN SELECT RAISE(ABORT, 'Rejected restart normalization'); END",
    );
    repository = createRepository();

    await expectLater(
      repository.initialize(monitorNetwork: false),
      throwsA(anything),
    );
    expect(repository.tasks, isEmpty);
  });

  test('successful resume clears task errors durably', () async {
    await enqueue(['one']);
    sources.read = (_) async => throw StateError('Source failure');
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    expect(repository.tasks.single.error, isNotNull);
    repository.updateNetwork(connected: false, wifi: false);
    await repository.resume();
    expect(repository.tasks.single.error, isNull);

    await repository.close();
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
    expect(repository.tasks.single.error, isNull);
  });

  test('a rejected failure transition stops visibly without persisting a false success', () async {
    await enqueue(['one', 'two']);
    final task = repository.tasks.first;
    sources.read = (_) async => throw StateError('Source failure');
    await database.customStatement(
      "CREATE TRIGGER reject_failure BEFORE UPDATE ON download_tasks "
      "WHEN NEW.state = 'failed' "
      "BEGIN SELECT RAISE(ABORT, 'Rejected failure state'); END",
    );

    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    expect(task.state, DownloadState.queued);
    expect(task.error, contains('存储异常'));
    expect(repository.error, isNotNull);
    expect(sources.requested, ['one', 'two']);
    expect(sources.pageReads, ['one']);
    await repository.close();
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
    // The stop indicator was in memory only, not a claimed durable write.
    expect(repository.tasks.first.state, DownloadState.paused);
    expect(repository.tasks.first.error, isNull);
    expect(repository.chapters, isEmpty);
  });

  test('a rejected start stops dispatch until manual resume', () async {
    await enqueue(['one', 'two']);
    final task = repository.tasks.first;
    await database.customStatement(
      "CREATE TRIGGER reject_start BEFORE UPDATE ON download_tasks "
      "WHEN NEW.state = 'downloading' "
      "BEGIN SELECT RAISE(ABORT, 'Rejected start'); END",
    );
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;

    expect(task.state, DownloadState.queued);
    expect(repository.error, isNotNull);
    expect(sources.requested, isEmpty);
    await database.customStatement('DROP TRIGGER reject_start');
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    expect(sources.requested, isEmpty);

    await repository.resume();
    await repository.idle;
    expect(repository.error, isNull);
    expect(repository.tasks, isEmpty);
    expect(repository.chapters.length, 2);
  });

  test(
    'a rejected pause leaves the live task and notifications unchanged',
    () async {
      await enqueue(['one']);
      final task = repository.tasks.single;
      var notifications = 0;
      repository.addListener(() => notifications++);
      await database.customStatement(
        "CREATE TRIGGER reject_pause BEFORE UPDATE ON download_tasks "
        "WHEN NEW.state = 'paused' "
        "BEGIN SELECT RAISE(ABORT, 'Rejected pause'); END",
      );

      await expectLater(repository.pause(task.id), throwsA(anything));

      expect(task.state, DownloadState.queued);
      expect(repository.tasks.single, same(task));
      expect(notifications, 0);
      expect(repository.error, isNull);
    },
  );
}
