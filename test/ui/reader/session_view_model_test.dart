import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart'
    show QueryExecutor, QueryInterceptor, ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/reading_session_view_model.dart';

const _comic = ComicIdentity('test', 'comic');

class _Chapter implements ChapterContent {
  _Chapter(this.title);
  @override
  final String title;
  @override
  int get pageCount => 10;
  @override
  Future<Uint8List> readPage(int index) async => throw StateError('No image');
}

class _ControlledWrites extends QueryInterceptor {
  Future<void> Function()? beforeSave;

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await beforeSave?.call();
    return executor.runInsert(statement, args);
  }
}

ChapterDirectory _directory() => ChapterDirectory(
  (_) async => {
    'items': [
      {'id': 'one', 'title': 'First chapter', 'order': 1},
      {'id': 'two', 'title': 'Second chapter', 'order': 2},
      {'id': 'three', 'title': 'Third chapter', 'order': 3},
    ],
  },
);

void main() {
  late AppDatabase database;
  late HistoryRepository history;
  late ReadingSessionViewModel model;
  late _ControlledWrites writes;

  setUp(() {
    writes = _ControlledWrites();
    database = AppDatabase.withExecutor(
      NativeDatabase.memory().interceptWith(writes),
    );
    history = HistoryRepository(HistoryStore(database));
    model = ReadingSessionViewModel(
      comic: _comic,
      directory: _directory(),
      loadChapter: (id) async => _Chapter(id),
      history: history,
    );
  });

  tearDown(() async {
    await model.close();
    await database.close();
  });

  test(
    'history saves the directory chapter title instead of the comic title',
    () async {
      await model.close();
      model = ReadingSessionViewModel(
        comic: _comic,
        summary: const ComicSummary(
          sourceId: 'test',
          id: 'comic',
          title: 'Comic title',
        ),
        directory: _directory(),
        loadChapter: (_) => _Chapter('Comic title'),
        history: history,
      );
      await model.loadInitial();
      model.reportPosition(model.session!, const ReadingPosition(pageIndex: 2));
      await model.flush();

      final entry = (await history.find(_comic))!;
      expect(entry.title, 'First chapter');
      expect(entry.comicTitle, 'Comic title');
      expect(entry.pageIndex, 2);
    },
  );

  test(
    'adjacent navigation shares the switch protocol and exposes chapter hints',
    () async {
      await model.close();
      final directory = _directory();
      model = ReadingSessionViewModel(
        comic: _comic,
        directory: directory,
        loadChapter: (id) => _Chapter(id),
        adjacentChapter: directory.adjacent,
        history: history,
      );
      await model.loadInitial();
      await Future<void>.delayed(Duration.zero);
      expect(model.hasPrevious, isFalse);
      expect(model.hasNext, isTrue);
      expect(model.nextTitle, 'Second chapter');
      model.reportPosition(model.session!, const ReadingPosition(pageIndex: 6));

      await model.switchAdjacent(1);
      await Future<void>.delayed(Duration.zero);
      expect(model.session!.chapterId, 'two');
      expect((await history.find(_comic))!.chapterId, 'one');
      expect((await history.find(_comic))!.position.pageIndex, 6);
      expect(model.previousTitle, 'First chapter');
      expect(model.nextTitle, 'Third chapter');
    },
  );

  test('closing waits for a slow save before releasing the session', () async {
    await model.loadInitial();
    final saving = Completer<void>();
    final release = Completer<void>();
    writes.beforeSave = () {
      if (!saving.isCompleted) saving.complete();
      return release.future;
    };
    final session = model.session!;
    model.reportPosition(session, const ReadingPosition(pageIndex: 1));
    await saving.future;
    model.reportPosition(session, const ReadingPosition(pageIndex: 8));
    var closed = false;
    final closing = model.close().then((_) => closed = true);
    await Future<void>.delayed(Duration.zero);
    expect(closed, isFalse);
    release.complete();
    await closing;
    expect((await history.find(_comic))!.position.pageIndex, 8);
  });

  test(
    'suspension flushes pending positions without ending the session',
    () async {
      await model.loadInitial();
      final session = model.session!;
      model.reportPosition(session, const ReadingPosition(pageIndex: 1));
      model.reportPosition(
        session,
        const ReadingPosition(pageIndex: 5, pageOffset: 0.25),
      );
      await model.flush();
      expect((await history.find(_comic))!.position.pageIndex, 5);
      model.reportPosition(session, const ReadingPosition(pageIndex: 6));
      await model.close();
      expect((await history.find(_comic))!.position.pageIndex, 6);
    },
  );

  for (final fails in [false, true]) {
    test(
      'closing during a switch ignores late ${fails ? 'failure' : 'success'}',
      () async {
        await model.close();
        final loading = Completer<ChapterContent>();
        final started = Completer<void>();
        model = ReadingSessionViewModel(
          comic: _comic,
          directory: _directory(),
          loadChapter: (id) {
            if (id == 'one') return _Chapter(id);
            started.complete();
            return loading.future;
          },
          history: history,
        );
        await model.loadInitial();
        model.reportPosition(
          model.session!,
          const ReadingPosition(pageIndex: 4),
        );
        final switching = model.switchTo('two');
        await started.future;
        await model.close();
        if (fails) {
          loading.completeError(StateError('Late failure'));
        } else {
          loading.complete(_Chapter('Unseen chapter'));
        }
        await switching;
        expect(model.session!.chapterId, 'one');
        final saved = (await history.find(_comic))!;
        expect(saved.chapterId, 'one');
        expect(saved.position.pageIndex, 4);
      },
    );
  }

  test('save failures report once per failure streak and never block switching or closing', () async {
    await model.close();
    final errors = <Object>[];
    model = ReadingSessionViewModel(
      comic: _comic,
      directory: _directory(),
      loadChapter: (id) => _Chapter(id),
      history: history,
      onSaveError: errors.add,
    );
    await model.loadInitial();
    final first = model.session!;
    writes.beforeSave = () async => throw StateError('Storage unavailable');
    model.reportPosition(first, const ReadingPosition(pageIndex: 1));
    await model.flush();
    model.reportPosition(first, const ReadingPosition(pageIndex: 2));
    await model.flush();
    expect(errors, hasLength(1));

    writes.beforeSave = null;
    model.reportPosition(first, const ReadingPosition(pageIndex: 3));
    await model.flush();
    expect((await history.find(_comic))!.position.pageIndex, 3);

    writes.beforeSave = () async =>
        throw StateError('Storage unavailable again');
    model.reportPosition(first, const ReadingPosition(pageIndex: 4));
    await model.switchTo('two');
    expect(errors, hasLength(2));
    expect(model.session!.chapterId, 'two');
    model.reportPosition(model.session!, const ReadingPosition(pageIndex: 5));
    await model.close();
    expect(errors, hasLength(3));
    // Failed positions are not retried by a later flush.
    writes.beforeSave = null;
    await model.close();
    expect((await history.find(_comic))!.position.pageIndex, 3);
  });

  test(
    'initial failure is retryable and late failure after close is ignored',
    () async {
      await model.close();
      final loading = Completer<ChapterContent>();
      var attempt = 0;
      model = ReadingSessionViewModel(
        comic: _comic,
        directory: _directory(),
        loadChapter: (id) => attempt++ == 0
            ? Future<ChapterContent>.error(StateError('Unavailable'))
            : loading.future,
        history: history,
      );
      await model.loadInitial();
      expect(model.error, isStateError);
      expect(model.session, isNull);
      final retry = model.loadInitial();
      expect(model.error, isNull);
      await model.close();
      loading.completeError(StateError('Late failure'));
      await retry;
      expect(model.session, isNull);
      expect(await history.find(_comic), isNull);
    },
  );

  test(
    'closing waits for removal and accepts the final outgoing position',
    () async {
      await model.loadInitial();
      final session = model.session!;
      model.reportPosition(session, const ReadingPosition(pageIndex: 1));
      final removed = Completer<void>();
      var closed = false;
      final closing = model
          .close(afterRemoval: removed.future)
          .then((_) => closed = true);
      await Future<void>.delayed(Duration.zero);
      expect(closed, isFalse);

      model.reportPosition(
        session,
        const ReadingPosition(pageIndex: 9, completed: true),
      );
      removed.complete();
      await closing;

      final saved = (await history.find(_comic))!;
      expect(saved.position.pageIndex, 9);
      expect(saved.position.completed, isTrue);
    },
  );

  test(
    'switching ignores overlapping requests and keeps the chapter on failure',
    () async {
      await model.close();
      final loading = Completer<ChapterContent>();
      model = ReadingSessionViewModel(
        comic: _comic,
        directory: _directory(),
        loadChapter: (id) => id == 'two' ? loading.future : _Chapter(id),
        history: history,
      );
      await model.loadInitial();
      final switching = model.switchTo('two');
      expect(model.switching, isTrue);
      await model.switchTo('three');
      expect(model.session!.chapterId, 'one');

      final expectation = expectLater(switching, throwsStateError);
      loading.completeError(StateError('Unavailable chapter'));
      await expectation;

      expect(model.session!.chapterId, 'one');
      expect(model.switching, isFalse);
      await model.switchTo('three');
      expect(model.session!.chapterId, 'three');
    },
  );

  test(
    'closing abandons initial loading without saving an unseen chapter',
    () async {
      await model.close();
      final loading = Completer<ChapterContent>();
      model = ReadingSessionViewModel(
        comic: _comic,
        directory: _directory(),
        loadChapter: (_) => loading.future,
        history: history,
      );
      final opening = model.loadInitial();
      await Future<void>.delayed(Duration.zero);

      await model.close();
      loading.complete(_Chapter('Late chapter'));
      await opening;

      expect(model.session, isNull);
      expect(await history.find(_comic), isNull);
    },
  );

  test(
    'switching saves the outgoing chapter and closing drains both chapters',
    () async {
      await model.loadInitial();
      final first = model.session!;
      model.reportPosition(first, const ReadingPosition(pageIndex: 1));
      model.reportPosition(first, const ReadingPosition(pageIndex: 6));

      await model.switchTo('two');

      expect((await history.find(_comic))!.position.pageIndex, 6);
      final second = model.session!;
      expect(second.chapterId, 'two');
      model.reportPosition(second, const ReadingPosition(pageIndex: 2));
      model.reportPosition(second, const ReadingPosition(pageIndex: 8));
      // The old surface can still report until its removal finishes.
      model.reportPosition(first, const ReadingPosition(pageIndex: 7));
      await model.close();

      final saved = (await history.find(_comic))!;
      expect(saved.chapterId, 'two');
      expect(saved.position.pageIndex, 8);
    },
  );

  test(
    'closing persists the last displayed position without waiting for debounce',
    () async {
      await model.loadInitial();
      final session = model.session!;
      model.reportPosition(session, const ReadingPosition(pageIndex: 1));
      model.reportPosition(
        session,
        const ReadingPosition(pageIndex: 7, pageOffset: 0.4),
      );

      await model.close();

      final saved = (await history.find(_comic))!;
      expect(saved.chapterId, 'one');
      expect(saved.position.pageIndex, 7);
      expect(saved.position.pageOffset, 0.4);
    },
  );
}
