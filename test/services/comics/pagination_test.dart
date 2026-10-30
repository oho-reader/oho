import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/comics/pagination.dart';
import 'package:oho/models/comics/comics.dart';

ComicPage page(List<String> ids, {String? next, int? total}) => ComicPage(
  items: [
    for (final id in ids) ComicSummary(sourceId: 'example', id: id, title: id),
  ],
  nextCursor: next,
  totalPages: total,
);

void main() {
  late ComicPaginationService pagination;
  late List<String?> calls;
  late Future<ComicPage> Function(String? cursor) fetch;

  setUp(() {
    calls = [];
    fetch = (cursor) async => cursor == null
        ? page(['a', 'b'], next: 'second', total: 5)
        : page(['c'], total: 2);
    pagination = ComicPaginationService((cursor) {
      calls.add(cursor);
      return fetch(cursor);
    });
  });
  tearDown(() => pagination.dispose());

  test('Construction is lazy; pages are cached for backward and forward navigation', () async {
    expect(calls, isEmpty);
    expect(pagination.state.current, isNull);
    pagination.previous();
    await pagination.next();
    await pagination.retry();
    expect(calls, isEmpty);
    await pagination.load();
    expect(pagination.state.current!.items.map((comic) => comic.id), [
      'a',
      'b',
    ]);
    await pagination.next();
    expect(pagination.state.index, 1);
    pagination.previous();
    expect(pagination.state.index, 0);
    await pagination.next();
    await pagination.next();
    await pagination.load();
    expect(pagination.state.index, 1);
    expect(calls, [null, 'second']);
  });

  test(
    'A discovered last page updates the total on all cached pages',
    () async {
      await pagination.load();
      await pagination.next();
      expect(pagination.state.pages.map((page) => page.totalPages), [2, 2]);
      expect(pagination.state.canNext, isFalse);
      pagination.previous();
      expect(pagination.state.current!.totalPages, 2);
      expect(pagination.state.canNext, isTrue);
    },
  );

  test('A changed nonterminal total updates all cached pages', () async {
    await pagination.load();
    fetch = (_) async => page(['c'], next: 'third', total: 4);
    await pagination.next();
    expect(pagination.state.pages.map((page) => page.totalPages), [4, 4]);
    fetch = (_) async => page(['d'], next: 'fourth');
    await pagination.next();
    expect(pagination.state.pages.map((page) => page.totalPages), [4, 4, 4]);
  });

  test(
    'Successful refresh replaces the cache and advances generation',
    () async {
      await pagination.load();
      await pagination.next();
      fetch = (_) async => page(['fresh'], next: 'new-cursor');
      await pagination.refresh();
      expect(calls, [null, 'second', null]);
      expect(pagination.state.index, 0);
      expect(pagination.state.pages, hasLength(1));
      expect(pagination.state.current!.items.single.id, 'fresh');
      expect(pagination.state.generation, 1);
      await pagination.next();
      expect(calls.last, 'new-cursor');
    },
  );

  test(
    'Failure retains the old page; retry requests the same opaque cursor',
    () async {
      await pagination.load();
      fetch = (_) => throw StateError('offline');
      await pagination.next();
      expect(pagination.state.index, 0);
      expect(pagination.state.current!.items, hasLength(2));
      expect(pagination.state.error, contains('offline'));
      expect(pagination.state.loading, isFalse);
      fetch = (_) async => page(['c']);
      await pagination.retry();
      expect(calls, [null, 'second', 'second']);
      expect(pagination.state.index, 1);
      expect(pagination.state.error, isNull);
      final count = calls.length;
      await pagination.retry();
      expect(calls, hasLength(count));
    },
  );

  test(
    'Failed refresh preserves cache and generation; retry still refreshes',
    () async {
      await pagination.load();
      await pagination.next();
      final old = pagination.state;
      fetch = (_) async => throw StateError('refresh failed');
      await pagination.refresh();
      expect(pagination.state.pages, same(old.pages));
      expect(pagination.state.index, 1);
      expect(pagination.state.generation, old.generation);
      fetch = (_) async => page(['fresh']);
      await pagination.retry();
      expect(calls, [null, 'second', null, null]);
      expect(pagination.state.pages, hasLength(1));
      expect(pagination.state.index, 0);
      expect(pagination.state.generation, old.generation + 1);
      expect(pagination.state.error, isNull);
    },
  );

  test(
    'Initial failure can retry; empty first pages are valid terminal results',
    () async {
      fetch = (_) async => throw StateError('initial failure');
      await pagination.load();
      expect(pagination.state.pages, isEmpty);
      expect(pagination.state.error, contains('initial failure'));
      fetch = (_) async => page([], next: 'bad-next', total: 5);
      await pagination.retry();
      expect(pagination.state.current!.items, isEmpty);
      expect(pagination.state.current!.totalPages, 1);
      expect(pagination.state.canNext, isFalse);
    },
  );

  for (final ids in <List<String>>[
    [],
    ['b', 'a'],
  ]) {
    test(
      'Empty or entirely repeated extra page $ids ends on the existing last page',
      () async {
        await pagination.load();
        fetch = (_) async => page(['c'], next: 'third', total: 5);
        await pagination.next();
        fetch = (_) async => page(ids, next: 'fourth', total: 8);
        await pagination.next();
        expect(pagination.state.index, 1);
        expect(pagination.state.pages, hasLength(2));
        expect(pagination.state.current!.items.single.id, 'c');
        expect(pagination.state.current!.nextCursor, isNull);
        expect(pagination.state.pages.map((page) => page.totalPages), [2, 2]);
        await pagination.next();
        expect(calls, [null, 'second', 'third']);
      },
    );
  }

  test(
    'Partially repeated pages preserve the source content and order',
    () async {
      await pagination.load();
      fetch = (_) async => page(['b', 'c', 'b'], next: 'third');
      await pagination.next();
      expect(pagination.state.current!.items.map((comic) => comic.id), [
        'b',
        'c',
        'b',
      ]);
      expect(pagination.state.canNext, isTrue);
    },
  );

  test('Duplicate detection uses comic identity, not titles', () async {
    await pagination.load();
    fetch = (_) async => ComicPage(
      items: [const ComicSummary(sourceId: 'other', id: 'a', title: 'a')],
    );
    await pagination.next();
    expect(pagination.state.index, 1);
    expect(pagination.state.current!.items.single.sourceId, 'other');
  });

  test('Repeated cursors terminate even when the page has new items', () async {
    await pagination.load();
    fetch = (_) async => page(['c'], next: 'third', total: 5);
    await pagination.next();
    fetch = (_) async => page(['d'], next: 'second', total: 5);
    await pagination.next();
    expect(pagination.state.index, 2);
    expect(pagination.state.canNext, isFalse);
    expect(pagination.state.pages.map((page) => page.totalPages), [3, 3, 3]);
  });

  test(
    'Declared total ends pagination even when a cursor is returned',
    () async {
      fetch = (_) async => page(['a'], next: 'bad-next', total: 1);
      await pagination.load();
      await pagination.next();
      expect(pagination.state.canNext, isFalse);
      expect(calls, [null]);
      expect(pagination.state.current!.nextCursor, isNull);
    },
  );

  test('Concurrent commands do not start duplicate work or change the current page', () async {
    await pagination.load();
    final response = Completer<ComicPage>();
    fetch = (_) => response.future;
    final next = pagination.next();
    expect(pagination.state.loading, isTrue);
    expect(pagination.state.current!.items, hasLength(2));
    await pagination.next();
    await pagination.refresh();
    await pagination.retry();
    pagination.previous();
    expect(calls, [null, 'second']);
    expect(pagination.state.index, 0);
    response.complete(page(['c']));
    await next;
    expect(pagination.state.index, 1);
    expect(pagination.state.loading, isFalse);
  });

  for (final fails in [false, true]) {
    test(
      'Replacing a disposed list ignores late ${fails ? 'failure' : 'success'}',
      () async {
        await pagination.load();
        final old = pagination;
        final response = Completer<ComicPage>();
        fetch = (_) => response.future;
        final next = old.next();
        var notifications = 0;
        old.addListener(() => notifications++);
        old.dispose();
        pagination = ComicPaginationService((_) async => page(['new query']));
        await pagination.load();
        if (fails) {
          response.completeError(StateError('old query failed'));
        } else {
          response.complete(page(['old query']));
        }
        await next;
        await old.refresh();
        await old.next();
        await old.load();
        await old.retry();
        old.previous();
        expect(notifications, 0);
        expect(pagination.state.current!.items.single.id, 'new query');
        expect(pagination.state.error, isNull);
        expect(calls, [null, 'second']);
      },
    );
  }

  test(
    'Published page lists, comic lists and old snapshots remain immutable',
    () async {
      final items = [
        const ComicSummary(sourceId: 'example', id: 'a', title: 'a'),
      ];
      final sourcePage = ComicPage(items: items, nextCursor: 'second');
      items.clear();
      fetch = (_) async => sourcePage;
      await pagination.load();
      final first = pagination.state;
      expect(() => first.pages.clear(), throwsUnsupportedError);
      expect(() => first.current!.items.clear(), throwsUnsupportedError);
      fetch = (_) async => page(['b']);
      await pagination.next();
      expect(first.pages, hasLength(1));
      expect(first.current!.items.single.id, 'a');
      expect(first.current!.nextCursor, 'second');
      expect(first.current!.totalPages, isNull);
    },
  );
}
