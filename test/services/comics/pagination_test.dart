import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/comics/pagination.dart';
import 'package:oho/models/comics/comics.dart';

ComicPage page(List<String> ids, {int? total}) => ComicPage(
  items: [
    for (final id in ids) ComicSummary(sourceId: 'example', id: id, title: id),
  ],
  totalPages: total,
);

void main() {
  late ComicPaginationService pagination;
  late List<int> calls;
  late Future<ComicPage> Function(int page) fetch;

  setUp(() {
    calls = [];
    fetch = (number) async => page(['page-$number'], total: 20);
    pagination = ComicPaginationService((number) {
      calls.add(number);
      return fetch(number);
    });
  });
  tearDown(() => pagination.dispose());

  test(
    'Lazy loading and direct sparse jumps never request intermediate pages',
    () async {
      await pagination.previous();
      await pagination.next();
      await pagination.retry();
      expect(calls, isEmpty);
      await pagination.load();
      await pagination.jumpTo(15);
      expect(calls, [1, 15]);
      expect(pagination.state.index, 14);
      expect(pagination.state.pages.keys, [0, 14]);
      expect(pagination.state.current!.items.single.id, 'page-15');
      await pagination.jumpTo(1);
      await pagination.jumpTo(15);
      expect(calls, [1, 15]);
      await pagination.previous();
      expect(calls, [1, 15, 14]);
      expect(pagination.state.index, 13);
      await pagination.next();
      expect(calls, [1, 15, 14]);
    },
  );

  test(
    'Rejects invalid ranges without changing state or requesting data',
    () async {
      await pagination.load();
      final old = pagination.state;
      for (final number in [-1, 0, 21]) {
        await pagination.jumpTo(number);
        expect(pagination.state, same(old));
      }
      expect(calls, [1]);
      await pagination.jumpTo(20);
      await pagination.next();
      expect(calls, [1, 20]);
      expect(pagination.state.canNext, isFalse);
    },
  );

  test(
    'Unknown total permits any positive page, including after empty results',
    () async {
      fetch = (_) async => page([]);
      await pagination.load();
      await pagination.jumpTo(500);
      expect(calls, [1, 500]);
      expect(pagination.state.index, 499);
      expect(pagination.state.current!.items, isEmpty);
      expect(pagination.state.totalPages, isNull);
      expect(pagination.state.canNext, isTrue);
      await pagination.next();
      expect(calls, [1, 500, 501]);
    },
  );

  test(
    'Empty target page preserves its number and source-provided total',
    () async {
      await pagination.load();
      fetch = (_) async => page([], total: 3);
      await pagination.jumpTo(15);
      expect(pagination.state.index, 14);
      expect(pagination.state.current!.items, isEmpty);
      expect(pagination.state.totalPages, 3);
      expect(pagination.state.canPrevious, isTrue);
      await pagination.jumpTo(2);
      expect(calls, [1, 15, 2]);
    },
  );

  test(
    'Source content, including repeats and ordering, is preserved',
    () async {
      fetch = (_) async => page(['b', 'a', 'b']);
      await pagination.load();
      await pagination.jumpTo(9);
      expect(pagination.state.index, 8);
      expect(pagination.state.current!.items.map((item) => item.id), [
        'b',
        'a',
        'b',
      ]);
      expect(pagination.state.totalPages, isNull);
      expect(pagination.state.canNext, isTrue);
    },
  );

  test(
    'Explicit totals survive cached navigation and responses omitting totals',
    () async {
      await pagination.load();
      fetch = (_) async => page(['new'], total: 18);
      await pagination.jumpTo(10);
      await pagination.jumpTo(1);
      expect(pagination.state.totalPages, 18);
      fetch = (_) async => page(['other']);
      await pagination.jumpTo(3);
      expect(pagination.state.totalPages, 18);
    },
  );

  test(
    'Jump failure stays on the target with no stale items; retry requests it',
    () async {
      await pagination.load();
      fetch = (_) async => throw StateError('offline');
      await pagination.jumpTo(12);
      expect(pagination.state.index, 11);
      expect(pagination.state.current, isNull);
      expect(pagination.state.error, contains('offline'));
      expect(pagination.state.canPrevious, isTrue);
      expect(pagination.state.canNext, isTrue);
      fetch = (number) async => page(['page-$number']);
      await pagination.retry();
      expect(calls, [1, 12, 12]);
      expect(pagination.state.current!.items.single.id, 'page-12');
      expect(pagination.state.error, isNull);
      await pagination.retry();
      expect(calls, [1, 12, 12]);
    },
  );

  test('A cached page remains reachable after a failed jump', () async {
    await pagination.load();
    fetch = (_) async => throw StateError('offline');
    await pagination.jumpTo(8);
    await pagination.jumpTo(1);
    expect(pagination.state.error, isNull);
    expect(pagination.state.current!.items.single.id, 'page-1');
    expect(calls, [1, 8]);
  });

  test('Initial errors retry page one', () async {
    fetch = (_) async => throw StateError('initial failure');
    await pagination.load();
    expect(pagination.state.pages, isEmpty);
    fetch = (_) async => page([]);
    await pagination.retry();
    expect(calls, [1, 1]);
    expect(pagination.state.current!.items, isEmpty);
    expect(pagination.state.error, isNull);
  });

  test('Refresh replaces sparse cache, resets unknown total and advances generation', () async {
    await pagination.load();
    await pagination.jumpTo(10);
    fetch = (_) async => page(['fresh']);
    await pagination.refresh();
    expect(calls, [1, 10, 1]);
    expect(pagination.state.pages.keys, [0]);
    expect(pagination.state.index, 0);
    expect(pagination.state.totalPages, isNull);
    expect(pagination.state.generation, 1);
  });

  test(
    'Failed refresh stays on page one and retry still replaces the cache',
    () async {
      await pagination.load();
      await pagination.jumpTo(10);
      fetch = (_) async => throw StateError('refresh failed');
      await pagination.refresh();
      expect(pagination.state.index, 0);
      expect(pagination.state.current, isNull);
      expect(pagination.state.pages.keys, [9]);
      fetch = (_) async => page(['fresh']);
      await pagination.retry();
      expect(calls, [1, 10, 1, 1]);
      expect(pagination.state.pages.keys, [0]);
      expect(pagination.state.generation, 1);
    },
  );

  test(
    'Concurrent commands cannot duplicate work or change the target',
    () async {
      await pagination.load();
      final response = Completer<ComicPage>();
      fetch = (_) => response.future;
      final request = pagination.jumpTo(8);
      expect(pagination.state.loading, isTrue);
      expect(pagination.state.index, 7);
      expect(pagination.state.current, isNull);
      await pagination.jumpTo(3);
      await pagination.next();
      await pagination.previous();
      await pagination.refresh();
      await pagination.retry();
      expect(calls, [1, 8]);
      response.complete(page(['eight']));
      await request;
      expect(pagination.state.current!.items.single.id, 'eight');
      expect(pagination.state.loading, isFalse);
    },
  );

  for (final fails in [false, true]) {
    test('Disposal ignores late ${fails ? 'failure' : 'success'}', () async {
      await pagination.load();
      final response = Completer<ComicPage>();
      fetch = (_) => response.future;
      final request = pagination.jumpTo(8);
      var notifications = 0;
      pagination.addListener(() => notifications++);
      pagination.dispose();
      if (fails) {
        response.completeError(StateError('old query'));
      } else {
        response.complete(page(['old query']));
      }
      await request;
      await pagination.refresh();
      await pagination.jumpTo(1);
      expect(notifications, 0);
      expect(calls, [1, 8]);
    });
  }

  test('Cache, item lists and old snapshots remain immutable', () async {
    final items = [
      const ComicSummary(sourceId: 'example', id: 'a', title: 'a'),
    ];
    final result = ComicPage(items: items);
    items.clear();
    fetch = (_) async => result;
    await pagination.load();
    final first = pagination.state;
    expect(() => first.pages.clear(), throwsUnsupportedError);
    expect(() => first.current!.items.clear(), throwsUnsupportedError);
    await pagination.jumpTo(10);
    expect(first.pages.keys, [0]);
    expect(first.current!.items.single.id, 'a');
  });
}
