import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/downloads/queue.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/services/database/database.dart';
import 'package:oho/data/services/database/downloads.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

const _a = ComicSummary(sourceId: 'site', id: 'a', title: 'A');
const _b = ComicSummary(sourceId: 'site', id: 'b', title: 'B');
const _c = ComicSummary(sourceId: 'site', id: 'c', title: 'C');

class _Preferences implements PreferencesStore {
  @override
  Future<bool?> getBool(String key) async => false;
  @override
  Future<String?> getString(String key) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  Future<Uint8List> Function(String)? read;
  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    requested.add(chapterId);
    return _Chapter(
      () async =>
          read == null ? Uint8List.fromList([1]) : await read!(chapterId),
    );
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
  late DownloadsStore store;
  late _Sources sources;
  late DownloadRepository repository;

  DownloadRepository createRepository() => DownloadRepository(
    DownloadQueue(store, preferences: _Preferences()),
    directory,
    sources: sources,
    validateImage: (_) async {},
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('download-order-');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    store = DownloadsStore(database);
    sources = _Sources();
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
  });

  tearDown(() async {
    await repository.close();
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> enqueue(ComicSummary comic, List<String> ids) =>
      repository.enqueue(comic, [
        for (var i = 0; i < ids.length; i++)
          ChapterInfo(id: ids[i], title: ids[i], order: i),
      ]);

  DownloadTask task(String chapter) => repository.tasks.singleWhere(
    (task) => task.content.chapter.id == chapter,
  );

  List<String> order() =>
      repository.tasks.map((task) => task.content.chapter.id).toList();

  test('both ordering levels survive updates, enqueue and restart', () async {
    await enqueue(_a, ['a1', 'a2']);
    await enqueue(_b, ['b1', 'b2']);
    await repository.reorderChapters(_a.identity, [
      task('a2').id,
      task('a1').id,
    ]);
    await repository.reorderComics([_b.identity.key, _a.identity.key]);
    await enqueue(_a, ['a3']);
    await enqueue(_c, ['c1']);
    await repository.pause(task('b1').id);
    expect(order(), ['b1', 'b2', 'a2', 'a1', 'a3', 'c1']);

    await repository.close();
    repository = createRepository();
    await repository.initialize(monitorNetwork: false);
    expect(order(), ['b1', 'b2', 'a2', 'a1', 'a3', 'c1']);
    expect(
      repository.tasks.every((t) => t.state == DownloadState.paused),
      isTrue,
    );
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    expect(sources.requested, isEmpty);
    await enqueue(_a, ['a4']);
    await repository.idle;
    expect(sources.requested, ['a4']);
    expect(task('a1').state, DownloadState.paused);
  });

  test(
    'reorder never preempts active work and skips paused chapters',
    () async {
      await enqueue(_a, ['a1', 'a2', 'a3']);
      await enqueue(_b, ['b1', 'b2']);
      final first = Completer<Uint8List>();
      sources.read = (id) async =>
          id == 'a1' ? await first.future : Uint8List.fromList([1]);
      repository.updateNetwork(connected: true, wifi: true);
      await _until(() => sources.requested.isNotEmpty);
      await repository.reorderComics([_b.identity.key, _a.identity.key]);
      await repository.reorderChapters(_a.identity, [
        task('a3').id,
        task('a2').id,
        task('a1').id,
      ]);
      await repository.pause(task('b1').id);
      expect(sources.requested, ['a1']);
      expect(task('a1').state, DownloadState.downloading);
      first.complete(Uint8List.fromList([1]));
      await repository.idle;
      expect(sources.requested, ['a1', 'b2', 'a3', 'a2']);
      expect(task('b1').state, DownloadState.paused);
    },
  );

  test('starting another comic does not preempt the active chapter', () async {
    await enqueue(_a, ['a1']);
    await enqueue(_b, ['b1']);
    await repository.controlComic(_b.identity, pause: true);
    final first = Completer<Uint8List>();
    sources.read = (id) async =>
        id == 'a1' ? await first.future : Uint8List.fromList([1]);
    repository.updateNetwork(connected: true, wifi: true);
    await _until(() => sources.requested.isNotEmpty);
    await repository.controlComic(_b.identity, pause: false);
    expect(task('b1').state, DownloadState.queued);
    expect(sources.requested, ['a1']);
    first.complete(Uint8List.fromList([1]));
    await repository.idle;
    expect(sources.requested, ['a1', 'b1']);
  });

  test('comic controls are scoped and start retries failures', () async {
    await enqueue(_a, ['a1', 'a2']);
    await enqueue(_b, ['b1']);
    await repository.pause(task('a1').id);
    await repository.pause(task('b1').id);
    sources.read = (_) async => throw StateError('Source failure');
    repository.updateNetwork(connected: true, wifi: true);
    await repository.idle;
    repository.updateNetwork(connected: false, wifi: false);
    await repository.resume(task('b1').id);
    expect(task('a2').state, DownloadState.failed);
    await repository.controlComic(_a.identity, pause: false);
    expect(task('a1').state, DownloadState.queued);
    expect(task('a2').state, DownloadState.queued);
    expect(task('a2').error, isNull);
    await repository.controlComic(_a.identity, pause: true);
    expect(task('a1').state, DownloadState.paused);
    expect(task('a2').state, DownloadState.paused);
    expect(task('b1').state, DownloadState.queued);
    await repository.resume(task('a2').id);
    expect(task('a1').state, DownloadState.paused);
    expect(task('a2').state, DownloadState.queued);
  });

  test(
    'stale reorder snapshots retain new work and ignore removed work',
    () async {
      await enqueue(_a, ['a1', 'a2']);
      await enqueue(_b, ['b1']);
      final ids = [task('a2').id, task('a1').id];
      await repository.cancel(task('a2').id);
      await enqueue(_a, ['a3']);
      await enqueue(_c, ['c1']);
      await repository.reorderChapters(_a.identity, ids);
      await repository.reorderComics([_b.identity.key, _a.identity.key]);
      expect(order(), ['b1', 'a1', 'a3', 'c1']);
      expect((await store.tasks()).length, 4);
    },
  );

  test(
    'failed ordering writes leave database and in-memory order intact',
    () async {
      await enqueue(_a, ['a1', 'a2']);
      final before = (await store.tasks()).map((task) => task.id).toList();
      await database.customStatement(
        "CREATE TRIGGER reject_reorder BEFORE INSERT ON download_tasks "
        "BEGIN SELECT RAISE(ABORT, 'Rejected'); END",
      );
      await expectLater(
        repository.reorderChapters(_a.identity, [task('a2').id, task('a1').id]),
        throwsA(anything),
      );
      expect(order(), ['a1', 'a2']);
      expect((await store.tasks()).map((task) => task.id), before);
    },
  );
}
