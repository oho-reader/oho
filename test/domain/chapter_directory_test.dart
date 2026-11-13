import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/source.dart';

Map<String, Object?> _chapter(String id, num order) => {
  'id': id,
  'title': id,
  'order': order,
};

void main() {
  test('concurrent consumers share requests and stop when complete', () async {
    final page = Completer<Map>();
    var calls = 0;
    final directory = ChapterDirectory((cursor) {
      calls++;
      expect(cursor, isNull);
      return page.future;
    });
    final first = directory.first();
    final membership = directory.requireChapter('one');
    final load = directory.loadNext();
    expect(calls, 1);
    page.complete({
      'items': [_chapter('one', 0)],
      'nextCursor': null,
    });
    expect(await first, 'one');
    await membership;
    await load;
    await directory.loadNext();
    expect(calls, 1);
    expect(directory.complete, isTrue);
    expect(() => directory.items.clear(), throwsUnsupportedError);
  });

  for (final invalid in <Map>[
    {
      'items': [_chapter('one', 1)],
      'nextCursor': null,
    },
    {
      'items': [_chapter('two', -1)],
      'nextCursor': null,
    },
    {
      'items': [_chapter('two', double.infinity)],
      'nextCursor': null,
    },
    {
      'items': [_chapter('two', 1)],
      'nextCursor': 'next',
    },
    {'items': [], 'nextCursor': 'later'},
  ]) {
    test(
      'invalid page preserves loaded items and retry cursor: $invalid',
      () async {
        var calls = 0;
        final directory = ChapterDirectory((cursor) async {
          calls++;
          if (calls == 1) {
            expect(cursor, isNull);
            return {
              'items': [_chapter('one', 0)],
              'nextCursor': 'next',
            };
          }
          expect(cursor, 'next');
          if (calls == 2) return invalid;
          return {
            'items': [_chapter('two', 1)],
            'nextCursor': null,
          };
        });
        await directory.loadNext();
        await expectLater(
          directory.loadNext(),
          throwsA(isA<SourceException>()),
        );
        expect(directory.items.map((item) => item.id), ['one']);
        expect(directory.complete, isFalse);
        await directory.loadNext();
        expect(directory.items.map((item) => item.id), ['one', 'two']);
        expect(directory.complete, isTrue);
      },
    );
  }

  test('position and adjacency load only the required pages', () async {
    var calls = 0;
    final directory = ChapterDirectory((cursor) async {
      calls++;
      return switch (cursor) {
        null => {
          'items': [_chapter('one', 0)],
          'nextCursor': 'second',
        },
        'second' => {
          'items': [_chapter('two', 1)],
          'nextCursor': 'third',
        },
        _ => {
          'items': [_chapter('three', 2)],
          'nextCursor': null,
        },
      };
    });
    expect(await directory.chapterPosition('one'), (
      number: 1,
      hasMultipleChapters: true,
    ));
    expect(calls, 2);
    expect(await directory.adjacent('one', -1), isNull);
    expect(await directory.adjacent('one', 1), 'two');
    expect(calls, 2);
    expect(await directory.adjacent('two', 1), 'three');
    expect(await directory.adjacent('three', 1), isNull);
    await expectLater(
      directory.requireChapter('missing'),
      throwsA(isA<SourceException>()),
    );
    expect(calls, 3);
  });

  test('a cursor cycle is rejected atomically', () async {
    final directory = ChapterDirectory(
      (cursor) async => switch (cursor) {
        null => {
          'items': [_chapter('one', 0)],
          'nextCursor': 'a',
        },
        'a' => {
          'items': [_chapter('two', 1)],
          'nextCursor': 'b',
        },
        _ => {
          'items': [_chapter('three', 2)],
          'nextCursor': 'a',
        },
      },
    );
    await directory.loadNext();
    await directory.loadNext();
    await expectLater(directory.loadNext(), throwsA(isA<SourceException>()));
    expect(directory.items.map((item) => item.id), ['one', 'two']);
  });
}
