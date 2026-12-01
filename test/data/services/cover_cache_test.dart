import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/cover_cache.dart';
import 'package:oho/domain/comic.dart';
import 'package:path/path.dart' as p;

ComicSummary _comic(
  String id, {
  String url = 'https://example.invalid/c.jpg',
}) => ComicSummary(sourceId: 'site', id: id, title: 'Comic $id', coverUrl: url);

void main() {
  test('persists covers on disk across restarts', () async {
    final directory = await Directory.systemTemp.createTemp('cover_cache_');
    addTearDown(() => directory.delete(recursive: true));

    var fetches = 0;
    final first = CoverCache(directory: directory);
    await first.initialize();
    final comic = _comic('one');
    final bytes = await first.getOrFetch(comic, () async {
      fetches++;
      return Uint8List.fromList([1, 2, 3, 4]);
    });
    expect(bytes, [1, 2, 3, 4]);
    expect(fetches, 1);
    await first.close();

    final second = CoverCache(directory: directory);
    addTearDown(second.close);
    await second.initialize();
    expect(await second.peekDisk(comic), [1, 2, 3, 4]);
    final restored = await second.getOrFetch(comic, () async {
      fetches++;
      return Uint8List.fromList([9, 9, 9]);
    });
    expect(restored, [1, 2, 3, 4]);
    expect(fetches, 1);
  });

  test(
    'deduplicates concurrent fetches and does not block other keys',
    () async {
      final directory = await Directory.systemTemp.createTemp('cover_cache_');
      addTearDown(() => directory.delete(recursive: true));

      final cache = CoverCache(directory: directory);
      addTearDown(cache.close);
      await cache.initialize();

      final cachedComic = _comic('cached');
      await cache.getOrFetch(
        cachedComic,
        () async => Uint8List.fromList([7, 8]),
      );

      final slowGate = Completer<void>();
      final slowStarted = Completer<void>();
      var slowFetches = 0;
      final slowComic = _comic('slow');
      final f1 = cache.getOrFetch(slowComic, () async {
        slowFetches++;
        slowStarted.complete();
        await slowGate.future;
        return Uint8List.fromList([1, 2]);
      });
      final f2 = cache.getOrFetch(slowComic, () async {
        slowFetches++;
        return Uint8List.fromList([3, 4]);
      });

      await slowStarted.future;
      final fastResult = await cache.getOrFetch(
        cachedComic,
        () async => fail('Should hit disk while another key fetches'),
      );
      expect(fastResult, [7, 8]);

      slowGate.complete();
      expect(await f1, [1, 2]);
      expect(await f2, [1, 2]);
      expect(slowFetches, 1);
    },
  );

  test('evicts non-retained covers before retained covers and has no time expiry', () async {
    final directory = await Directory.systemTemp.createTemp('cover_cache_');
    addTearDown(() => directory.delete(recursive: true));

    var now = DateTime(2026, 1, 1);
    final cache = CoverCache(
      directory: directory,
      maxBytes: 10,
      now: () => now,
    );
    addTearDown(cache.close);
    await cache.initialize();

    final browsing1 = _comic('b1');
    final retained1 = _comic('r1');
    final browsing2 = _comic('b2');
    final retained2 = _comic('r2');

    cache.retain({retained1.identity.key, retained2.identity.key});

    await cache.getOrFetch(browsing1, () async => Uint8List(4));
    now = now.add(const Duration(minutes: 1));
    await cache.getOrFetch(retained1, () async => Uint8List(4));
    now = now.add(const Duration(minutes: 1));
    await cache.getOrFetch(browsing2, () async => Uint8List(4));

    // Advance clock by 30 days: no time-based expiry should occur.
    now = now.add(const Duration(days: 30));
    expect(await cache.peekDisk(browsing1), hasLength(4));
    expect(await cache.peekDisk(retained1), hasLength(4));
    expect(await cache.peekDisk(browsing2), hasLength(4));

    // Fetching retained2 pushes total to 16 > 10; non-retained browsing2 & browsing1
    // must be evicted before retained1 (even though browsing1 was touched at +30d,
    // wait: all three were touched in order b1, r1, b2 during peekDisk above).
    now = now.add(const Duration(minutes: 1));
    await cache.getOrFetch(retained2, () async => Uint8List(4));
    await cache.flush();

    expect(await cache.peekDisk(browsing1), isNull);
    expect(await cache.peekDisk(browsing2), isNull);
    expect(await cache.peekDisk(retained1), hasLength(4));
    expect(await cache.peekDisk(retained2), hasLength(4));

    // Exceeding budget with only retained entries evicts oldest retained entry.
    final retained3 = _comic('r3');
    cache.retain({
      retained1.identity.key,
      retained2.identity.key,
      retained3.identity.key,
    });
    now = now.add(const Duration(minutes: 1));
    await cache.getOrFetch(retained3, () async => Uint8List(4));
    await cache.flush();

    expect(await cache.peekDisk(retained1), isNull);
    expect(await cache.peekDisk(retained2), hasLength(4));
    expect(await cache.peekDisk(retained3), hasLength(4));
  });

  test('coverUrl change misses cache and manual replace blocks stale in-flight fetch', () async {
    final directory = await Directory.systemTemp.createTemp('cover_cache_');
    addTearDown(() => directory.delete(recursive: true));

    final cache = CoverCache(directory: directory);
    addTearDown(cache.close);
    await cache.initialize();

    var notifications = 0;
    cache.addListener(() => notifications++);

    final v1 = _comic('book', url: 'https://example.invalid/1.jpg');
    expect(await cache.getOrFetch(v1, () async => Uint8List.fromList([1])), [
      1,
    ]);

    final v2 = _comic('book', url: 'https://example.invalid/2.jpg');
    expect(await cache.peekDisk(v2), isNull);
    expect(await cache.getOrFetch(v2, () async => Uint8List.fromList([2])), [
      2,
    ]);

    final started = Completer<void>();
    final gate = Completer<void>();
    final v3 = _comic('book', url: 'https://example.invalid/3.jpg');
    final staleRequest = cache.getOrFetch(v3, () async {
      started.complete();
      await gate.future;
      return Uint8List.fromList([3]);
    });
    await started.future;

    await cache.replace(v3, Uint8List.fromList([99]));
    gate.complete();
    await staleRequest;

    await Future<void>.delayed(Duration.zero);
    expect(notifications, 1);
    expect(await cache.peekDisk(v3), [99]);
  });

  test('missing disk file self-heals on next getOrFetch', () async {
    final directory = await Directory.systemTemp.createTemp('cover_cache_');
    addTearDown(() => directory.delete(recursive: true));

    final cache = CoverCache(directory: directory);
    addTearDown(cache.close);
    await cache.initialize();

    final comic = _comic('book');
    await cache.getOrFetch(comic, () async => Uint8List.fromList([1, 2]));
    for (final entity in directory.listSync()) {
      if (entity is File && p.basename(entity.path) != 'index.json') {
        entity.deleteSync();
      }
    }

    expect(await cache.peekDisk(comic), isNull);
    var refetched = false;
    final fresh = await cache.getOrFetch(comic, () async {
      refetched = true;
      return Uint8List.fromList([3, 4]);
    });
    expect(refetched, isTrue);
    expect(fresh, [3, 4]);
  });

  test('ComicCache initialization cleans legacy v2 cover files while keeping details', () async {
    final directory = await Directory.systemTemp.createTemp('comic_cache_');
    addTearDown(() => directory.delete(recursive: true));

    final comic = _comic('book');
    final legacyCover = File(p.join(directory.path, 'deadbeef'));
    final legacyTmp = File(p.join(directory.path, 'deadbeef.tmp'));
    await legacyCover.writeAsBytes([1, 2, 3]);
    await legacyTmp.writeAsBytes([4, 5, 6]);
    await File(p.join(directory.path, 'index.json')).writeAsString(
      jsonEncode({
        'version': 2,
        'details': {comic.identity.key: comic.toJson()},
        'covers': {
          comic.identity.key: {'url': comic.coverUrl, 'used': 1, 'size': 3},
        },
        'revisions': {'site': '1'},
      }),
    );

    final cache = ComicCache(directory: directory);
    addTearDown(cache.close);
    await cache.initialize();

    expect(legacyCover.existsSync(), isFalse);
    expect(legacyTmp.existsSync(), isFalse);
    expect(cache.details(comic.identity)?.summary.title, 'Comic book');

    final migrated = jsonDecode(
      await File(p.join(directory.path, 'index.json')).readAsString(),
    ) as Map;
    expect(migrated['version'], 3);
    expect(migrated.containsKey('covers'), isFalse);
  });

  test('clear removes cached files, resets totalBytes, advances epoch, and forces refetch', () async {
    final directory = await Directory.systemTemp.createTemp('cover_cache_');
    addTearDown(() => directory.delete(recursive: true));

    final cache = CoverCache(directory: directory);
    addTearDown(cache.close);
    await cache.initialize();

    final c1 = _comic('one', url: 'https://example.invalid/1.jpg');
    final c2 = _comic('two', url: 'https://example.invalid/2.jpg');
    cache.retain({c1.identity.key});

    var fetches = 0;
    await cache.getOrFetch(c1, () async {
      fetches++;
      return Uint8List.fromList([1, 2, 3]);
    });
    await cache.getOrFetch(c2, () async {
      fetches++;
      return Uint8List.fromList([4, 5, 6, 7]);
    });
    expect(cache.totalBytes, 7);
    expect(fetches, 2);

    final beforeEpoch1 = cache.epoch(c1.identity);
    final beforeEpoch2 = cache.epoch(c2.identity);
    var notifications = 0;
    cache.addListener(() => notifications++);

    await cache.clear();
    await Future<void>.delayed(Duration.zero);

    expect(cache.totalBytes, 0);
    expect(notifications, 1);
    expect(cache.epoch(c1.identity), greaterThan(beforeEpoch1));
    expect(cache.epoch(c2.identity), greaterThan(beforeEpoch2));
    expect(await cache.peekDisk(c1), isNull);
    expect(await cache.peekDisk(c2), isNull);

    final remainingFiles = directory
        .listSync()
        .whereType<File>()
        .map((f) => p.basename(f.path))
        .toList();
    expect(remainingFiles, ['index.json']);

    // Re-opening from disk confirms cleared state persisted.
    final reopened = CoverCache(directory: directory);
    addTearDown(reopened.close);
    await reopened.initialize();
    expect(reopened.totalBytes, 0);
    expect(await reopened.peekDisk(c1), isNull);

    // Next getOrFetch forces fresh network fetch.
    final fresh = await cache.getOrFetch(c1, () async {
      fetches++;
      return Uint8List.fromList([9, 8]);
    });
    expect(fresh, [9, 8]);
    expect(fetches, 3);
    expect(cache.totalBytes, 2);
  });

  test('clear blocks stale in-flight fetches from writing back', () async {
    final directory = await Directory.systemTemp.createTemp('cover_cache_');
    addTearDown(() => directory.delete(recursive: true));

    final cache = CoverCache(directory: directory);
    addTearDown(cache.close);
    await cache.initialize();

    final comic = _comic('slow');
    final started = Completer<void>();
    final gate = Completer<void>();
    final stale = cache.getOrFetch(comic, () async {
      started.complete();
      await gate.future;
      return Uint8List.fromList([1, 2, 3]);
    });
    await started.future;

    await cache.clear();
    gate.complete();
    await stale;

    expect(cache.totalBytes, 0);
    expect(await cache.peekDisk(comic), isNull);

    var refetched = false;
    final fresh = await cache.getOrFetch(comic, () async {
      refetched = true;
      return Uint8List.fromList([4, 5]);
    });
    expect(refetched, isTrue);
    expect(fresh, [4, 5]);
    expect(cache.totalBytes, 2);
  });

  test('clear on empty cache still advances epoch and notifies', () async {
    final cache = CoverCache();
    addTearDown(cache.close);

    final comic = _comic('empty');
    final before = cache.epoch(comic.identity);
    var notifications = 0;
    cache.addListener(() => notifications++);

    await cache.clear();
    await Future<void>.delayed(Duration.zero);

    expect(cache.totalBytes, 0);
    expect(cache.epoch(comic.identity), greaterThan(before));
    expect(notifications, 1);
  });
}
