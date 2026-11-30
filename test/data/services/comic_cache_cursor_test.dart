import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/comic_cache.dart';

void main() {
  test('CursorListKey canonicalizes nested map order', () {
    final cache = ComicCache();
    addTearDown(cache.close);

    final first = cache.cursorList(
      CursorListKey.list(
        sourceId: 'site',
        revision: 'r1',
        target: const {'b': 2, 'a': 1},
        baseFilters: const {'y': '2', 'x': '1'},
        filters: const {
          'sort': 'new',
          'nested': {'k2': 'v2', 'k1': 'v1'},
        },
      ),
    );
    final second = cache.cursorList(
      CursorListKey.list(
        sourceId: 'site',
        revision: 'r1',
        target: const {'a': 1, 'b': 2},
        baseFilters: const {'x': '1', 'y': '2'},
        filters: const {
          'nested': {'k1': 'v1', 'k2': 'v2'},
          'sort': 'new',
        },
      ),
    );

    expect(identical(first, second), isTrue);
  });

  test('CursorListKey.list distinguishes omitted and empty baseFilters', () {
    final cache = ComicCache();
    addTearDown(cache.close);

    final category = cache.cursorList(
      CursorListKey.list(
        sourceId: 'site',
        revision: 'r1',
        target: const {'id': 'all'},
      ),
    );
    final explore = cache.cursorList(
      CursorListKey.list(
        sourceId: 'site',
        revision: 'r1',
        target: const {'id': 'all'},
        baseFilters: const {},
      ),
    );

    expect(identical(category, explore), isFalse);
  });

  test('refreshCursorHeads targets only matching source and kind', () {
    final cache = ComicCache();
    addTearDown(cache.close);

    final favA = cache.cursorList(
      CursorListKey.favorites(
        sourceId: 'siteA',
        revision: 'r1',
        folderId: 'f1',
      ),
    );
    final favA2 = cache.cursorList(
      CursorListKey.favorites(
        sourceId: 'siteA',
        revision: 'r1',
        folderId: 'f2',
      ),
    );
    final listA = cache.cursorList(
      CursorListKey.list(
        sourceId: 'siteA',
        revision: 'r1',
        target: const {'id': 'home'},
      ),
    );
    final searchA = cache.cursorList(
      CursorListKey.search(sourceId: 'siteA', revision: 'r1', query: 'cat'),
    );
    final favB = cache.cursorList(
      CursorListKey.favorites(
        sourceId: 'siteB',
        revision: 'r1',
        folderId: 'f1',
      ),
    );

    cache.refreshCursorHeads('siteA', kind: CursorListKind.favorites);

    expect(favA.refreshHead, isTrue);
    expect(favA2.refreshHead, isTrue);
    expect(listA.refreshHead, isFalse);
    expect(searchA.refreshHead, isFalse);
    expect(favB.refreshHead, isFalse);
  });

  test('syncSources prunes cursor caches only for changed sources', () {
    final cache = ComicCache();
    addTearDown(cache.close);

    cache.syncSources({'siteA': 'r1', 'siteB': 'r1'});
    final keyA = CursorListKey.favorites(
      sourceId: 'siteA',
      revision: 'r1',
      folderId: 'f1',
    );
    final keyB = CursorListKey.favorites(
      sourceId: 'siteB',
      revision: 'r1',
      folderId: 'f1',
    );
    final beforeA = cache.cursorList(keyA);
    final beforeB = cache.cursorList(keyB);

    cache.syncSources({'siteA': 'r2', 'siteB': 'r1'});

    final afterA = cache.cursorList(keyA);
    final afterB = cache.cursorList(keyB);
    expect(identical(beforeA, afterA), isFalse);
    expect(identical(beforeB, afterB), isTrue);
  });
}
