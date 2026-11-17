import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/download_queue.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/downloads_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/source.dart';

import '../../helpers/memory_preferences.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'comic', title: 'Comic');
const _chapter = ChapterInfo(id: 'chapter', title: 'Chapter', order: 0);

class _Chapter implements ChapterContent {
  _Chapter(this.pageCount, this.read);
  @override
  final int pageCount;
  final Future<Uint8List> Function(int) read;
  @override
  String get title => 'Chapter';
  @override
  Future<Uint8List> readPage(int index) => read(index);
}

class _Sources implements SourceRepository {
  late ChapterContent content;
  final requested = <String>[];
  int coverRequests = 0;
  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    requested.add(chapterId);
    return content;
  }

  @override
  Future<Uint8List?> cover(ComicSummary comic) async {
    coverRequests++;
    return null;
  }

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
  late List<Duration> delays;
  late List<Completer<void>> timers;
  late List<int> reads;
  late AppLog log;
  late Directory logs;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('download-retry-');
    logs = await Directory.systemTemp.createTemp('download-retry-logs-');
    log = AppLog(debugBuild: false, console: false);
    await log.start(directory: logs);
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    sources = _Sources();
    delays = [];
    timers = [];
    reads = [];
    preferences = MemoryPreferences();
    await preferences.setBool(DownloadQueue.wifiKey, false);
    repository = DownloadRepository(
      DownloadQueue(DownloadsStore(database), preferences: preferences),
      directory,
      sources: sources,
      log: log,
      validateImage: (bytes) async {
        if (bytes.isEmpty) throw StateError('Empty image');
      },
      retryDelay: (duration) {
        delays.add(duration);
        final timer = Completer<void>();
        timers.add(timer);
        return timer.future;
      },
    );
    await repository.initialize(monitorNetwork: false);
    repository.updateNetwork(connected: true, wifi: true);
  });

  tearDown(() async {
    await repository.close();
    await log.close();
    await logs.delete(recursive: true);
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<List<Map<String, dynamic>>> persisted() async {
    await log.flush();
    return [
      await for (final file in logs.list())
        if (file is File && file.path.endsWith('.jsonl'))
          for (final line in const LineSplitter().convert(
            await file.readAsString(),
          ))
            jsonDecode(line) as Map<String, dynamic>,
    ];
  }

  Future<void> start(int pages, Future<Uint8List> Function(int) read) async {
    sources.content = _Chapter(pages, (index) {
      reads.add(index);
      return read(index);
    });
    await repository.enqueue(_comic, [_chapter]);
  }

  test(
    'Hitomi gallery enqueue persists a visible task and reports duplicates',
    () async {
      const comic = ComicSummary(
        sourceId: 'hitomi',
        id: '1877711',
        title: 'Test gallery',
        readingMode: 'gallery',
      );
      const chapter = ChapterInfo(
        id: '__gallery__',
        title: 'Gallery',
        order: 0,
      );
      repository.updateNetwork(connected: false, wifi: false);

      final added = await repository.enqueue(comic, [chapter]);
      expect(added.added, 1);
      expect(added.alreadyQueued, 0);
      expect(added.alreadyDownloaded, 0);
      expect(
        repository.tasks.single.content.comic.identity.key,
        comic.identity.key,
      );
      expect(await DownloadsStore(database).tasks(), hasLength(1));

      final duplicate = await repository.enqueue(comic, [chapter]);
      expect(duplicate.added, 0);
      expect(duplicate.alreadyQueued, 1);
      expect(duplicate.alreadyDownloaded, 0);
      expect(repository.tasks, hasLength(1));
    },
  );

  test(
    'completed gallery enqueue reports downloaded instead of queue success',
    () async {
      const comic = ComicSummary(
        sourceId: 'hitomi',
        id: '1877711',
        title: 'Test gallery',
        readingMode: 'gallery',
      );
      const chapter = ChapterInfo(
        id: '__gallery__',
        title: 'Gallery',
        order: 0,
      );
      sources.content = _Chapter(312, (_) async => Uint8List.fromList([1]));
      await repository.enqueue(comic, [chapter]);
      await repository.idle;
      expect(repository.tasks, isEmpty);
      expect(repository.chapters.single.pageCount, 312);

      final result = await repository.enqueue(comic, [chapter]);
      expect(result.added, 0);
      expect(result.alreadyQueued, 0);
      expect(result.alreadyDownloaded, 1);
      expect(repository.tasks, isEmpty);
      expect(await DownloadsStore(database).tasks(), isEmpty);
    },
  );

  test('gallery metadata failures remain visible in the queue', () async {
    sources.content = _Chapter(0, (_) async => Uint8List(0));
    final result = await repository.enqueue(_comic, [_chapter]);
    await repository.idle;
    expect(result.added, 1);
    expect(repository.tasks.single.state, DownloadState.failed);
    expect(repository.tasks.single.error, contains('章节没有图片'));
    final duplicate = await repository.enqueue(_comic, [_chapter]);
    expect(duplicate.added, 0);
    expect(duplicate.alreadyQueued, 1);
    expect(repository.tasks.single.state, DownloadState.failed);
  });

  test('reuses the supplied cover without requesting it again', () async {
    final cover = Uint8List.fromList([7, 8, 9]);
    sources.content = _Chapter(1, (_) async => Uint8List.fromList([1]));

    await repository.enqueue(_comic, [_chapter], cover: cover);
    await repository.idle;

    expect(repository.chapters, hasLength(1));
    expect(sources.coverRequests, 0);
    expect(await repository.cover(repository.chapters.single), cover);

    await repository.close();
    repository = DownloadRepository(
      DownloadQueue(DownloadsStore(database), preferences: preferences),
      directory,
      sources: sources,
    );
    await repository.initialize(monitorNetwork: false);
    expect(await repository.cover(repository.chapters.single), cover);
    expect(sources.coverRequests, 0);
  });

  test('fetches the cover when none was supplied', () async {
    await start(1, (_) async => Uint8List.fromList([1]));
    await repository.idle;

    expect(repository.chapters, hasLength(1));
    expect(sources.coverRequests, 1);
    final records = await persisted();
    expect(
      records.where((e) => '${e['event']}'.startsWith('page_read')),
      isEmpty,
    );
    expect(records.where((e) => e['event'] == 'completed'), hasLength(1));
  });

  test(
    'changed chapter metadata publishes matching checkpoint progress',
    () async {
      final pending = Completer<Uint8List>();
      await start(
        3,
        (index) async =>
            index == 2 ? await pending.future : Uint8List.fromList([index]),
      );
      await _until(
        () => repository.tasks.single.completed == 2 && reads.length == 3,
      );
      await repository.pause();
      pending.complete(Uint8List.fromList([2]));
      await repository.idle;
      sources.content = _Chapter(1, (_) async => Uint8List.fromList([1]));
      final invalidProgress = <int>[];
      repository.addListener(() {
        for (final task in repository.tasks) {
          if (task.completed > task.content.pageCount) {
            invalidProgress.add(task.completed);
          }
        }
      });

      await repository.resume();
      await repository.idle;
      expect(invalidProgress, isEmpty);
      expect(repository.chapters.single.pageCount, 1);
    },
  );

  test('503 blocks new work, drains active reads and stays serial', () async {
    final pending = List.generate(8, (_) => Completer<Uint8List>());
    var first = true;
    await start(8, (index) {
      if (index == 0 && first) {
        first = false;
        return Future.error(ImageHttpException(503));
      }
      return pending[index].future;
    });
    await _until(() => timers.length == 1 && reads.length == 4);
    pending[1].complete(Uint8List.fromList([1]));
    pending[2].complete(Uint8List.fromList([2]));
    pending[3].complete(Uint8List.fromList([3]));
    await _until(() => repository.tasks.single.completed == 3);
    expect(reads, [0, 1, 2, 3]);
    expect(repository.tasks.single.state, DownloadState.downloading);
    timers.single.complete();
    await _until(() => reads.length == 5);
    expect(reads.last, 0);
    for (final index in [0, 4, 5, 6, 7]) {
      expect(reads.last, index);
      final count = reads.length;
      pending[index].complete(Uint8List.fromList([index]));
      if (index != 7) await _until(() => reads.length == count + 1);
    }
    await repository.idle;
    expect(repository.tasks, isEmpty);
    expect(repository.chapters.single.pageCount, 8);
  });

  test(
    '503 throttling survives reorder and an in-flight concurrency change',
    () async {
      await repository.setConcurrency(3);
      final pending = List.generate(4, (_) => Completer<Uint8List>());
      var first = true;
      await start(4, (index) {
        if (index == 0 && first) {
          first = false;
          return Future.error(ImageHttpException(503));
        }
        return pending[index].future;
      });
      await _until(() => timers.length == 1 && reads.length == 3);
      sources.content = _Chapter(1, (_) async => Uint8List.fromList([1]));
      await repository.enqueue(_comic, [
        const ChapterInfo(id: 'next', title: 'Next', order: 1),
        const ChapterInfo(id: 'last', title: 'Last', order: 2),
      ]);
      final tasks = repository.tasks;
      await repository.reorderChapters(_comic.identity, [
        tasks[2].id,
        tasks[1].id,
        tasks[0].id,
      ]);
      await repository.setConcurrency(2);
      pending[1].complete(Uint8List.fromList([1]));
      pending[2].complete(Uint8List.fromList([2]));
      await _until(() => tasks.first.completed == 2);
      expect(reads, [0, 1, 2]);
      expect(sources.requested, ['chapter']);
      timers.single.complete();
      await _until(() => reads.length == 4);
      expect(reads.last, 0);
      pending[0].complete(Uint8List.fromList([0]));
      await _until(() => reads.length == 5);
      expect(reads.last, 3);
      pending[3].complete(Uint8List.fromList([3]));
      await repository.idle;
      expect(repository.concurrency, 2);
      expect(sources.requested, ['chapter', 'last', 'next']);
      expect(repository.chapters.length, 3);
    },
  );

  test('503 retries five times with exponential backoff then fails', () async {
    await start(1, (_) async => throw ImageHttpException(503));
    for (var i = 0; i < 5; i++) {
      await _until(() => timers.length == i + 1);
      final base = [2000, 4000, 8000, 16000, 30000][i];
      expect(delays[i].inMilliseconds, inInclusiveRange(base, base + 250));
      expect(reads.length, i + 1);
      timers[i].complete();
    }
    await repository.idle;
    expect(reads.length, 6);
    expect(delays.length, 5);
    expect(repository.tasks.single.state, DownloadState.failed);
    expect(repository.tasks.single.error, contains('503'));
    final records = await persisted();
    expect(
      records.where((e) => e['event'] == 'page_read_failed'),
      hasLength(6),
    );
    final entries = decodeDiagnostics((
      lines: (await log.snapshot()).lines,
      debug: false,
    ));
    expect(
      entries.where(LogFilter().matches).where((e) => e.isProblem),
      hasLength(1),
    );
  });

  test('simultaneous 503s wait for all cooldowns', () async {
    final attempts = <int, int>{};
    await start(5, (index) async {
      attempts[index] = (attempts[index] ?? 0) + 1;
      if (index < 4 && attempts[index] == 1) throw ImageHttpException(503);
      return Uint8List.fromList([index]);
    });
    await _until(() => timers.length == 4);
    for (final timer in timers.take(3)) {
      timer.complete();
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(reads.length, 4);
    timers.last.complete();
    await repository.idle;
    expect(repository.chapters.single.pageCount, 5);
    expect(reads.length, 9);
    final records = await persisted();
    expect(
      records.where((e) => '${e['event']}'.startsWith('page_read')),
      isEmpty,
    );
    expect(records.where((e) => e['event'] == 'retries'), hasLength(1));
    final entries = decodeDiagnostics((
      lines: (await log.snapshot()).lines,
      debug: false,
    ));
    expect(
      entries.where(LogFilter().matches).where((e) => e.isProblem),
      isEmpty,
    );
  });

  test(
    'pause interrupts cooldown and resume keeps completed checkpoints',
    () async {
      var failPage = true;
      await start(2, (index) async {
        if (index == 1 && failPage) throw ImageHttpException(503);
        return Uint8List.fromList([index]);
      });
      await _until(
        () => timers.isNotEmpty && repository.tasks.single.completed == 1,
      );
      await repository.pause();
      await repository.idle;
      expect(repository.tasks.single.state, DownloadState.paused);
      final before = reads.length;
      timers.single.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(reads.length, before);
      failPage = false;
      await repository.resume();
      await repository.idle;
      expect(reads.where((index) => index == 0).length, 1);
      expect(repository.chapters.single.pageCount, 2);
    },
  );

  for (final action in ['cancel', 'close', 'disconnect']) {
    test('$action interrupts 503 cooldown without late retries', () async {
      await start(1, (_) async => throw ImageHttpException(503));
      await _until(() => timers.length == 1);
      if (action == 'cancel') {
        await repository.cancel(repository.tasks.single.id);
      } else if (action == 'close') {
        await repository.close();
      } else {
        repository.updateNetwork(connected: false, wifi: false);
      }
      await repository.idle;
      timers.single.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(reads.length, 1);
      if (action == 'cancel') expect(repository.tasks, isEmpty);
    });
  }

  test(
    'a new task uses configured concurrency after a throttled task',
    () async {
      var failFirst = true;
      await start(1, (_) async {
        if (failFirst) {
          failFirst = false;
          throw ImageHttpException(503);
        }
        return Uint8List.fromList([1]);
      });
      await _until(() => timers.length == 1);
      timers.single.complete();
      await repository.idle;
      final pending = Completer<Uint8List>();
      sources.content = _Chapter(4, (index) {
        reads.add(index);
        return pending.future;
      });
      await repository.enqueue(_comic, [
        const ChapterInfo(id: 'next', title: 'Next', order: 1),
      ]);
      await _until(() => reads.length == 6);
      pending.complete(Uint8List.fromList([2]));
      await repository.idle;
      expect(repository.chapters.length, 2);
      expect(repository.concurrency, 4);
    },
  );

  for (final status in [403, 404, 500, 502]) {
    test('HTTP $status keeps existing failure behavior', () async {
      await start(1, (_) async => throw ImageHttpException(status));
      await repository.idle;
      expect(reads.length, 1);
      expect(delays, isEmpty);
      expect(repository.tasks.single.state, DownloadState.failed);
    });
  }

  test('network errors retain the existing two retries', () async {
    await start(
      1,
      (_) async => throw const SourceException('networkError', 'Offline'),
    );
    for (var i = 0; i < 2; i++) {
      await _until(() => timers.length == i + 1);
      final base = 1000 * (1 << i);
      expect(delays[i].inMilliseconds, inInclusiveRange(base, base + 250));
      timers[i].complete();
    }
    await repository.idle;
    expect(reads.length, 3);
    expect(repository.tasks.single.state, DownloadState.failed);
  });
}
