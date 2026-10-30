import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/history.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/services/reader/reader.dart';
import 'package:oho/models/sources/sources.dart';

class _History extends History {
  _History(super.repository);
  int reads = 0;
  Object? readError;

  @override
  Future<HistoryEntry?> find(ComicIdentity comic) {
    reads++;
    if (readError != null) throw readError!;
    return super.find(comic);
  }

  Future<HistoryEntry?> persisted(ComicIdentity comic) => super.find(comic);
}

class _Chapter implements ReadingChapter {
  _Chapter(this.title);
  @override
  final String title;
  @override
  int get pageCount => 4;
  @override
  Future<Uint8List> readPage(int index) async => Uint8List(0);
}

void main() {
  const comic = ComicIdentity('example', 'comic');
  const summary = ComicSummary(
    sourceId: 'example',
    id: 'comic',
    title: 'Comic title',
    coverUrl: 'https://example.org/cover.jpg',
  );
  const savedPosition = ReadingPosition(
    pageIndex: 2,
    pageOffset: 0.3,
    completed: true,
  );
  late AppDatabase database;
  late _History history;
  late ComicDirectoryService directory;
  late List<String?> directoryCalls;
  late List<String> opened;
  late Future<ReadingChapter> Function(String id) load;

  setUp(() {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    history = _History(HistoryRepository(database));
    directoryCalls = [];
    directory = ComicDirectoryService((cursor) async {
      directoryCalls.add(cursor);
      return {
        'items': [
          {'id': 'first', 'title': 'First', 'order': 1},
          {'id': 'second', 'title': 'Second', 'order': 2},
        ],
        'nextCursor': null,
      };
    });
    opened = [];
    load = (id) async => _Chapter('Chapter $id');
  });
  tearDown(() => database.close());

  Future<void> remember(String chapterId) => history.save(
    comic: comic,
    chapterId: chapterId,
    title: 'Old chapter',
    summary: summary,
    pageCount: 4,
    position: savedPosition,
  );

  Future<ReadingSession> prepare({
    String? explicit,
    ReadingResumePolicy policy = ReadingResumePolicy.requireSavedChapter,
    bool withHistory = true,
    void Function(Object)? onSaveError,
  }) => ReadingSession.prepare(
    comic: comic,
    summary: summary,
    directory: directory,
    explicitChapterId: explicit,
    resumePolicy: policy,
    loadChapter: (id) {
      opened.add(id);
      return load(id);
    },
    history: withHistory ? history : null,
    onSaveError: onSaveError,
  );

  void expectBeginning(ReadingSession session) {
    expect(session.position.pageIndex, 0);
    expect(session.position.pageOffset, 0);
    expect(session.position.completed, isFalse);
  }

  test('New reading loads the first chapter lazily and does not save during preparation', () async {
    expect(directoryCalls, isEmpty);
    final session = await prepare();
    expect(history.reads, 1);
    expect(directoryCalls, [null]);
    expect(opened, ['first']);
    expect(session.chapterId, 'first');
    expectBeginning(session);
    expect(await history.persisted(comic), isNull);
  });

  test('Continue reads history once and restores position without loading the directory', () async {
    await remember('saved');
    final session = await prepare();
    expect(history.reads, 1);
    expect(directoryCalls, isEmpty);
    expect(opened, ['saved']);
    expect(session.chapterId, 'saved');
    expect(session.position.pageIndex, savedPosition.pageIndex);
    expect(session.position.pageOffset, savedPosition.pageOffset);
    expect(session.position.completed, isTrue);
  });

  test('Explicit selection overrides history and does not read history or directory', () async {
    await remember('saved');
    history.readError = StateError('history unavailable');
    final session = await prepare(explicit: 'chosen');
    expect(history.reads, 0);
    expect(directoryCalls, isEmpty);
    expect(opened, ['chosen']);
    expect(session.chapterId, 'chosen');
    expectBeginning(session);
    expect((await history.persisted(comic))!.chapterId, 'saved');
    session.progress.report(const ReadingPosition());
    await session.progress.flush();
    final persisted = (await history.persisted(comic))!;
    expect(persisted.chapterId, 'chosen');
    expect(persisted.pageIndex, 0);
    expect(persisted.title, 'Chapter chosen');
    expect(persisted.comicTitle, summary.title);
    expect(persisted.coverUrl, summary.coverUrl);
  });

  test(
    'A missing saved detail chapter fails without fallback or deleting history',
    () async {
      await remember('removed');
      load = (_) async =>
          throw const SourceException('notFound', 'Missing chapter');
      await expectLater(
        prepare(),
        throwsA(
          isA<SourceException>()
              .having((error) => error.code, 'code', 'notFound')
              .having((error) => error.message, 'message', '历史章节已失效，请重新选择章节'),
        ),
      );
      expect(history.reads, 1);
      expect(opened, ['removed']);
      expect(directoryCalls, isEmpty);
      final persisted = (await history.persisted(comic))!;
      expect(persisted.chapterId, 'removed');
      expect(persisted.position.pageIndex, 2);
    },
  );

  for (final explicit in [null, 'chosen']) {
    test(
      'Only a restored chapter gets a history-specific notFound error: explicit=$explicit',
      () async {
        final error = const SourceException(
          'notFound',
          'Original missing chapter',
        );
        load = (_) async => throw error;
        await expectLater(prepare(explicit: explicit), throwsA(same(error)));
        expect(opened, [explicit ?? 'first']);
        expect(await history.persisted(comic), isNull);
      },
    );
  }

  test('Explicit selection of a missing chapter preserves its original error despite saved history', () async {
    await remember('saved');
    final error = const SourceException('notFound', 'Chosen chapter missing');
    load = (_) async => throw error;
    await expectLater(prepare(explicit: 'chosen'), throwsA(same(error)));
    expect(history.reads, 0);
    expect(directoryCalls, isEmpty);
    expect(opened, ['chosen']);
    expect((await history.persisted(comic))!.chapterId, 'saved');
  });

  for (final code in ['timeout', 'requestFailed', 'authenticationRequired']) {
    test('Continue preserves $code errors without fallback', () async {
      await remember('saved');
      final error = SourceException(code, 'Original error');
      load = (_) async => throw error;
      await expectLater(prepare(), throwsA(same(error)));
      expect(opened, ['saved']);
      expect(directoryCalls, isEmpty);
      expect((await history.persisted(comic))!.chapterId, 'saved');
    });
  }

  test(
    'Downloaded reading falls back only when the saved chapter is absent',
    () async {
      await remember('not-downloaded');
      final session = await prepare(
        policy: ReadingResumePolicy.firstAvailableChapter,
      );
      expect(history.reads, 1);
      expect(directoryCalls, [null]);
      expect(opened, ['first']);
      expect(session.chapterId, 'first');
      expectBeginning(session);
      expect((await history.persisted(comic))!.chapterId, 'not-downloaded');
      session.progress.report(const ReadingPosition(pageIndex: 1));
      await session.progress.flush();
      final persisted = (await history.persisted(comic))!;
      expect(persisted.chapterId, 'first');
      expect(persisted.pageIndex, 1);
    },
  );

  test('A downloaded saved chapter restores its position', () async {
    await remember('second');
    final session = await prepare(
      policy: ReadingResumePolicy.firstAvailableChapter,
    );
    expect(history.reads, 1);
    expect(opened, ['second']);
    expect(session.position.pageIndex, 2);
    expect(session.position.pageOffset, 0.3);
  });

  test(
    'Download membership checks every directory page before choosing fallback',
    () async {
      await remember('saved');
      directory = ComicDirectoryService((cursor) async {
        directoryCalls.add(cursor);
        return {
          'items': [
            {
              'id': cursor == null ? 'first' : 'saved',
              'title': 'Chapter',
              'order': cursor == null ? 1 : 2,
            },
          ],
          'nextCursor': cursor == null ? 'next' : null,
        };
      });
      final session = await prepare(
        policy: ReadingResumePolicy.firstAvailableChapter,
      );
      expect(directoryCalls, [null, 'next']);
      expect(opened, ['saved']);
      expect(session.position.pageIndex, 2);
    },
  );

  test('Explicit offline selection never falls back, even when it is not downloaded', () async {
    await remember('second');
    final error = StateError('Not downloaded');
    load = (_) async => throw error;
    await expectLater(
      prepare(
        explicit: 'chosen',
        policy: ReadingResumePolicy.firstAvailableChapter,
      ),
      throwsA(same(error)),
    );
    expect(history.reads, 0);
    expect(directoryCalls, isEmpty);
    expect(opened, ['chosen']);
    expect((await history.persisted(comic))!.chapterId, 'second');
  });

  test('Corrupt downloaded files do not trigger fallback', () async {
    await remember('second');
    final error = StateError('章节文件缺失或损坏，请在本地删除后重新下载');
    load = (_) async => throw error;
    await expectLater(
      prepare(policy: ReadingResumePolicy.firstAvailableChapter),
      throwsA(same(error)),
    );
    expect(opened, ['second']);
    expect((await history.persisted(comic))!.chapterId, 'second');
  });

  test('A downloaded saved chapter preserves notFound load errors without fallback', () async {
    await remember('second');
    final error = const SourceException(
      'notFound',
      'Downloaded chapter unavailable',
    );
    load = (_) async => throw error;
    await expectLater(
      prepare(policy: ReadingResumePolicy.firstAvailableChapter),
      throwsA(same(error)),
    );
    expect(opened, ['second']);
    expect((await history.persisted(comic))!.chapterId, 'second');
  });

  for (final policy in ReadingResumePolicy.values) {
    test(
      'Empty directory fails without loading or changing history: $policy',
      () async {
        await remember('missing');
        directory = ComicDirectoryService(
          (_) async => {'items': [], 'nextCursor': null},
        );
        if (policy == ReadingResumePolicy.requireSavedChapter) {
          // A new comic needs its first chapter; existing history is tested above.
          await history.delete([comic]);
        }
        await expectLater(
          prepare(policy: policy),
          throwsA(
            isA<SourceException>().having(
              (error) => error.message,
              'message',
              '暂无章节',
            ),
          ),
        );
        expect(opened, isEmpty);
        expect(
          (await history.persisted(comic))?.chapterId,
          policy == ReadingResumePolicy.firstAvailableChapter
              ? 'missing'
              : null,
        );
      },
    );
  }

  test(
    'Directory errors propagate rather than causing fallback loads',
    () async {
      await remember('second');
      final error = StateError('directory unavailable');
      directory = ComicDirectoryService((_) async => throw error);
      await expectLater(
        prepare(policy: ReadingResumePolicy.firstAvailableChapter),
        throwsA(same(error)),
      );
      expect(opened, isEmpty);
      expect((await history.persisted(comic))!.chapterId, 'second');
    },
  );

  test('History errors propagate rather than silently starting over', () async {
    final error = StateError('history unavailable');
    history.readError = error;
    await expectLater(prepare(), throwsA(same(error)));
    expect(opened, isEmpty);
    expect(directoryCalls, isEmpty);
  });

  test('Reading without a history store still prepares and flushes', () async {
    final session = await prepare(withHistory: false);
    expect(history.reads, 0);
    expect(session.chapterId, 'first');
    session.progress.report(const ReadingPosition(pageIndex: 1));
    await session.progress.flush();
    expect(await history.persisted(comic), isNull);
  });
}
