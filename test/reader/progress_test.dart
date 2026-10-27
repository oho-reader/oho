import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/content/reading_position.dart';
import 'package:oho/reader/progress.dart';

void main() {
  testWidgets('first position saves immediately; later positions debounce', (
    tester,
  ) async {
    final saved = <ReadingPosition>[];
    final progress = ReadingProgress(
      save: (position) async => saved.add(position),
    );

    progress.report(const ReadingPosition());
    await tester.pump();
    expect(saved.map((position) => position.pageIndex), [0]);

    progress.report(const ReadingPosition(pageIndex: 1));
    await tester.pump(const Duration(milliseconds: 299));
    expect(saved, hasLength(1));
    progress.report(const ReadingPosition(pageIndex: 2));
    await tester.pump(const Duration(milliseconds: 299));
    expect(saved, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(saved.map((position) => position.pageIndex), [0, 2]);
    await progress.flush();
  });

  testWidgets('duplicates do not delay saving; offsets and completion count', (
    tester,
  ) async {
    final saved = <ReadingPosition>[];
    final progress = ReadingProgress(
      save: (position) async => saved.add(position),
    );
    progress.report(const ReadingPosition());
    await tester.pump();
    progress.report(const ReadingPosition(pageIndex: 1, pageOffset: 0.2));
    await tester.pump(const Duration(milliseconds: 200));
    progress.report(const ReadingPosition(pageIndex: 1, pageOffset: 0.20005));
    await tester.pump(const Duration(milliseconds: 100));
    expect(saved, hasLength(2));
    expect(saved.last.pageOffset, 0.2);

    progress.report(const ReadingPosition(pageIndex: 1, pageOffset: 0.2002));
    await progress.flush();
    expect(saved, hasLength(3));
    progress.report(
      const ReadingPosition(pageIndex: 1, pageOffset: 0.2002, completed: true),
    );
    await progress.flush();
    expect(saved, hasLength(4));
    expect(saved.last.completed, isTrue);
    progress.report(
      const ReadingPosition(pageIndex: 2, pageOffset: 0.2002, completed: true),
    );
    await progress.flush();
    await progress.flush();
    expect(saved, hasLength(5));
    await tester.pump(const Duration(seconds: 1));
    expect(saved, hasLength(5));
  });

  testWidgets(
    'flush saves once, serializes slow writes and awaits completion',
    (tester) async {
      final first = Completer<void>();
      final last = Completer<void>();
      final started = <int>[];
      final progress = ReadingProgress(
        save: (position) {
          started.add(position.pageIndex);
          return position.pageIndex == 0 ? first.future : last.future;
        },
      );
      progress.report(const ReadingPosition());
      await tester.pump();
      progress.report(const ReadingPosition(pageIndex: 1));
      progress.report(const ReadingPosition(pageIndex: 2));
      var finished = false;
      final flushed = progress.flush().then((_) => finished = true);
      final again = progress.flush();
      await tester.pump();
      expect(started, [0]);
      expect(finished, isFalse);
      first.complete();
      await tester.pump();
      expect(started, [0, 2]);
      expect(finished, isFalse);
      last.complete();
      await flushed;
      await again;
      expect(finished, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(started, [0, 2]);
    },
  );

  testWidgets('failures do not break writes and notify once until recovery', (
    tester,
  ) async {
    final errors = <Object>[];
    final attempted = <int>[];
    var fail = true;
    final progress = ReadingProgress(
      save: (position) async {
        attempted.add(position.pageIndex);
        if (fail) throw StateError('write failed');
      },
      onError: errors.add,
    );
    progress.report(const ReadingPosition());
    await progress.flush();
    progress.report(const ReadingPosition(pageIndex: 1));
    await progress.flush();
    expect(attempted, [0, 1]);
    expect(errors, hasLength(1));

    // A failure does not introduce automatic retries or change deduplication.
    progress.report(const ReadingPosition(pageIndex: 1));
    await progress.flush();
    expect(attempted, [0, 1]);
    fail = false;
    progress.report(const ReadingPosition(pageIndex: 2));
    await progress.flush();
    fail = true;
    progress.report(const ReadingPosition(pageIndex: 3));
    await progress.flush();
    expect(attempted, [0, 1, 2, 3]);
    expect(errors, hasLength(2));
  });
}
