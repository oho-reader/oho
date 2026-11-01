import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/comics/pagination.dart';

ComicPage cursorPage(String? next) =>
    ComicPage(items: [], nextCursor: next, pagination: 'cursor');

void main() {
  test('Cursor is opaque, empty pages advance, retries reuse cursor, cached back and refresh reset', () async {
    final calls = <String?>[];
    var fail = true;
    final pagination = ComicPaginationService(
      (_) => throw StateError('Page addressing is forbidden'),
      fetchCursor: (cursor) async {
        calls.add(cursor);
        if (cursor == null) return cursorPage(' opaque p=2 & token ');
        if (fail) throw StateError('temporary');
        return cursorPage(null);
      },
    );
    addTearDown(pagination.dispose);
    await pagination.load();
    expect(pagination.state.totalPages, isNull);
    expect(pagination.state.canNext, isTrue);
    await pagination.jumpTo(50);
    expect(calls, [null]);
    await pagination.next();
    expect(pagination.state.index, 1);
    expect(pagination.state.error, contains('temporary'));
    expect(pagination.state.canNext, isFalse);
    fail = false;
    await pagination.retry();
    expect(calls, [null, ' opaque p=2 & token ', ' opaque p=2 & token ']);
    expect(pagination.state.canNext, isFalse);
    await pagination.previous();
    await pagination.next();
    expect(calls, hasLength(3));
    await pagination.refresh();
    expect(calls.last, isNull);
    expect(pagination.state.index, 0);
    expect(pagination.state.pages.keys, [0]);
    await pagination.jumpTo(3);
    expect(calls, hasLength(4));
  });

  test('Refresh failure stays at head and retries null instead of old continuation', () async {
    var fail = false;
    final calls = <String?>[];
    final pagination = ComicPaginationService(
      (_) async => cursorPage(null),
      fetchCursor: (cursor) async {
        calls.add(cursor);
        if (fail) throw StateError('refresh failed');
        return cursorPage(cursor == null ? 'next' : null);
      },
    );
    addTearDown(pagination.dispose);
    await pagination.load();
    await pagination.next();
    fail = true;
    await pagination.refresh();
    expect(pagination.state.index, 0);
    expect(pagination.state.pages, isEmpty);
    expect(pagination.state.canNext, isFalse);
    fail = false;
    await pagination.retry();
    expect(calls, [null, 'next', null, null]);
    expect(pagination.state.pages.keys, [0]);
  });

  test('Cursor cycles and pagination mode mismatches are errors, never implicit end', () async {
    final pagination = ComicPaginationService(
      (_) async => cursorPage(null),
      fetchCursor: (cursor) async => cursorPage(
        cursor == null
            ? 'a'
            : cursor == 'a'
            ? 'b'
            : 'a',
      ),
    );
    addTearDown(pagination.dispose);
    await pagination.load();
    await pagination.next();
    await pagination.next();
    expect(pagination.state.error, contains('Repeated cursor'));
    expect(pagination.state.current, isNull);
    await pagination.previous();
    expect(pagination.state.index, 1);
    final mismatch = ComicPaginationService(
      (_) async => ComicPage(items: []),
      fetchCursor: (_) async => ComicPage(items: []),
    );
    addTearDown(mismatch.dispose);
    await mismatch.load();
    expect(mismatch.state.error, contains('mode mismatch'));
  });

  test(
    'Page mode still jumps directly and disposal discards late cursor results',
    () async {
      final calls = <int>[];
      final pagination = ComicPaginationService((page) async {
        calls.add(page);
        return ComicPage(items: [], totalPages: 100);
      });
      addTearDown(pagination.dispose);
      await pagination.load();
      await pagination.jumpTo(80);
      expect(calls, [1, 80]);
      final pending = Completer<ComicPage>();
      final closed = ComicPaginationService(
        (_) => pending.future,
        fetchCursor: (_) => pending.future,
      );
      final loading = closed.load();
      closed.dispose();
      pending.complete(cursorPage('next'));
      await loading;
      expect(closed.state.current, isNull);
    },
  );
}
