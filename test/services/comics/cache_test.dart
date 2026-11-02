import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/services/comics/cache.dart';

ComicSummary comic(String id, {String source = 'source', String? url}) =>
    ComicSummary(
      sourceId: source,
      id: id,
      title: id,
      coverUrl: url ?? 'https://covers/$id',
    );

void main() {
  test(
    'Concurrent library entries share one transfer and survive restart offline',
    () async {
      final directory = await Directory.systemTemp.createTemp('oho-cache-');
      addTearDown(() => directory.delete(recursive: true));
      final cache = ComicCache(directory: directory);
      await cache.initialize();
      cache.syncSources({'source': 'v1'});
      cache.remember('source', comic('a').toJson());
      cache.putList('explore', 'source', {
        'items': ['a'],
      });
      final pending = Completer<Uint8List>();
      var calls = 0;
      Future<Uint8List> fetch() {
        calls++;
        return pending.future;
      }

      final first = cache.cover(comic('a'), 'v1', fetch);
      final second = cache.cover(comic('a'), 'v1', fetch);
      pending.complete(Uint8List.fromList([1, 2, 3]));
      expect(await first, [1, 2, 3]);
      expect(await second, [1, 2, 3]);
      expect(calls, 1);
      await cache.close();

      final restored = ComicCache(directory: directory);
      await restored.initialize();
      addTearDown(restored.close);
      restored.syncSources({'source': 'v1'});
      expect(
        restored.summary(comic('a').identity)?.coverUrl,
        comic('a').coverUrl,
      );
      expect(restored.list('explore')?['items'], ['a']);
      expect(
        await restored.cover(
          comic('a'),
          'v1',
          () async => throw StateError('offline'),
        ),
        [1, 2, 3],
      );
    },
  );

  test('Expired covers are deleted without fetching, including unvisited old entries', () async {
    final directory = await Directory.systemTemp.createTemp('oho-expiry-');
    addTearDown(() => directory.delete(recursive: true));
    var now = DateTime(2026);
    final cache = ComicCache(directory: directory, now: () => now);
    await cache.initialize();
    var calls = 0;
    Future<Uint8List> fetch() async {
      calls++;
      return Uint8List.fromList([1]);
    }

    await cache.cover(comic('old'), 'v1', fetch);
    await cache.close();
    now = now.add(const Duration(days: 8));
    final restored = ComicCache(directory: directory, now: () => now);
    await restored.initialize();
    addTearDown(restored.close);
    final files = await directory
        .list()
        .where((file) => !file.path.endsWith('.json'))
        .toList();
    expect(files, isEmpty);
    expect(calls, 1);
    await restored.cover(comic('old'), 'v1', fetch);
    expect(calls, 2);
  });

  test('Live expiry removes disk bytes without any further browsing', () async {
    final directory = await Directory.systemTemp.createTemp('oho-live-expiry-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = ComicCache(
      directory: directory,
      coverLifetime: const Duration(milliseconds: 20),
    );
    await cache.initialize();
    addTearDown(cache.close);
    var calls = 0;
    await cache.cover(comic('a'), 'v1', () async {
      calls++;
      return Uint8List.fromList([1]);
    });
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await cache.flush();
    final covers = await directory
        .list()
        .where((file) => !file.path.endsWith('.json'))
        .toList();
    expect(covers, isEmpty);
    expect(calls, 1);
  });

  test('Partial fresh metadata is shared without clearing omitted fields or other sources', () async {
    final cache = ComicCache();
    addTearDown(cache.close);
    cache.remember('source', {
      ...comic('a').toJson(),
      'description': 'description',
      'status': 'ongoing',
    });
    cache.remember('source', {'id': 'a', 'title': 'new title'});
    expect(cache.resolve(comic('a')).title, 'new title');
    expect(cache.resolve(comic('a')).coverUrl, comic('a').coverUrl);
    expect(cache.details(comic('a').identity)?.description, 'description');
    expect(cache.resolve(comic('a', source: 'other')).title, 'a');
    cache.remember('source', {'id': 'a', 'coverUrl': null}, details: true);
    expect(cache.resolve(comic('a')).coverUrl, isNull);
    expect(cache.hasRecentDetails(comic('a').identity), isTrue);
  });

  test('LRU bounds cover bytes and failures remain retryable', () async {
    var now = DateTime(2026);
    final cache = ComicCache(maxCoverBytes: 6, now: () => now);
    addTearDown(cache.close);
    final calls = <String, int>{};
    Future<Uint8List> load(String id) {
      now = now.add(const Duration(seconds: 1));
      return cache.cover(comic(id), 'v1', () async {
        calls[id] = (calls[id] ?? 0) + 1;
        return Uint8List.fromList([1, 2, 3]);
      });
    }

    await load('a');
    await load('b');
    await load('a');
    await load('c');
    await load('a');
    await load('b');
    expect(calls, {'a': 1, 'b': 2, 'c': 1});
    await expectLater(
      cache.cover(comic('fail'), 'v1', () async => throw StateError('failed')),
      throwsStateError,
    );
    expect(
      await cache.cover(
        comic('fail'),
        'v1',
        () async => Uint8List.fromList([4]),
      ),
      [4],
    );
  });

  test('Removing a source rejects late covers even if the same revision is re-enabled', () async {
    final cache = ComicCache();
    addTearDown(cache.close);
    cache.syncSources({'source': 'v1'});
    final pending = Completer<Uint8List>();
    final old = cache.cover(comic('a'), 'v1', () => pending.future);
    await Future<void>.delayed(Duration.zero);
    cache.syncSources({});
    cache.syncSources({'source': 'v1'});
    pending.complete(Uint8List.fromList([1]));
    await old;
    expect(
      await cache.cover(comic('a'), 'v1', () async => Uint8List.fromList([2])),
      [2],
    );
  });

  test('Changed source revisions and cover URLs invalidate cache and late responses', () async {
    final cache = ComicCache();
    addTearDown(cache.close);
    cache.syncSources({'source': 'v1'});
    cache.remember('source', comic('a').toJson());
    cache.putList('explore', 'source', {
      'items': ['a'],
    });
    final pending = Completer<Uint8List>();
    final old = cache.cover(comic('a'), 'v1', () => pending.future);
    await Future<void>.delayed(Duration.zero);
    cache.syncSources({'source': 'v2'});
    pending.complete(Uint8List.fromList([1]));
    await old;
    expect(cache.list('explore'), isNull);
    expect(
      await cache.cover(comic('a'), 'v2', () async => Uint8List.fromList([2])),
      [2],
    );
    final changed = comic('a', url: 'https://covers/new');
    cache.remember('source', changed.toJson());
    expect(
      await cache.cover(changed, 'v2', () async => Uint8List.fromList([3])),
      [3],
    );
    expect(
      await cache.cover(
        changed,
        'v2',
        () async => throw StateError('already cached'),
      ),
      [3],
    );
  });
}
