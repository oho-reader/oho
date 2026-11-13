import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/reading_progress.dart';

ReadingPosition _position(int index, {double offset = 0}) =>
    ReadingPosition(pageIndex: index, pageOffset: offset);

void main() {
  testWidgets('first save is immediate; later reports debounce and coalesce', (
    tester,
  ) async {
    final saved = <ReadingPosition>[];
    final writer = ReadingProgressWriter(
      save: (position) async => saved.add(position),
    );
    writer.report(_position(0));
    await tester.pump();
    expect(saved.map((position) => position.pageIndex), [0]);
    writer.report(_position(1));
    await tester.pump(const Duration(milliseconds: 200));
    writer.report(_position(2));
    await tester.pump(const Duration(milliseconds: 299));
    expect(saved, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(saved.map((position) => position.pageIndex), [0, 2]);
    await writer.flush();
    await writer.flush();
    expect(saved, hasLength(2));
  });

  test('flush drains pending reports and serializes slow writes', () async {
    final firstSave = Completer<void>();
    final saved = <int>[];
    final writer = ReadingProgressWriter(
      save: (position) async {
        saved.add(position.pageIndex);
        if (position.pageIndex == 0) await firstSave.future;
      },
    );
    writer.report(_position(0));
    await Future<void>.delayed(Duration.zero);
    writer.report(_position(1));
    var drained = false;
    final flush = writer.flush().then((_) => drained = true);
    await Future<void>.delayed(Duration.zero);
    expect(saved, [0]);
    expect(drained, isFalse);
    firstSave.complete();
    await flush;
    expect(saved, [0, 1]);
    writer.report(_position(1, offset: 0.00001));
    await writer.flush();
    expect(saved, [0, 1]);
  });

  test(
    'flush retries the latest failed position without another report',
    () async {
      var fail = true;
      final saved = <int>[];
      final writer = ReadingProgressWriter(
        save: (position) async {
          if (fail) throw StateError('storage unavailable');
          saved.add(position.pageIndex);
        },
      );
      writer.report(_position(4));
      await writer.flush();
      expect(saved, isEmpty);
      fail = false;
      await writer.flush();
      await writer.flush();
      expect(saved, [4]);
    },
  );

  test('a late failure cannot overwrite a newer position', () async {
    final started = Completer<void>();
    final firstSave = Completer<void>();
    final attempts = <int>[];
    final writer = ReadingProgressWriter(
      save: (position) async {
        attempts.add(position.pageIndex);
        if (position.pageIndex == 0) {
          started.complete();
          await firstSave.future;
          throw StateError('late storage failure');
        }
      },
    );
    writer.report(_position(0));
    await started.future;
    writer.report(_position(1));
    final flushed = writer.flush();
    firstSave.complete();
    await flushed;
    await writer.flush();
    expect(attempts, [0, 1]);
  });

  test(
    'failures are suppressed per streak and successful saves reset it',
    () async {
      var fail = true;
      final errors = <Object>[];
      final saved = <int>[];
      final writer = ReadingProgressWriter(
        save: (position) async {
          saved.add(position.pageIndex);
          if (fail) throw StateError('save failed');
        },
        onError: errors.add,
      );
      writer.report(_position(0));
      await writer.flush();
      writer.report(_position(1));
      await writer.flush();
      expect(errors, hasLength(1));
      await writer.flush();
      expect(saved, [0, 1, 1]);
      fail = false;
      writer.report(_position(2));
      await writer.flush();
      fail = true;
      writer.report(_position(3));
      await writer.flush();
      expect(errors, hasLength(2));
      expect(saved, [0, 1, 1, 2, 3]);
    },
  );
}
