import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/read_later.dart';
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/read_later/read_later.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/comics/cache_retention.dart';
import 'package:oho/services/downloads/downloads.dart';

import '../../support/ui_source.dart';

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
      cache.retain({comic('a').identity.key});
      cache.rememberDetails('source', comic('a').toJson());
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
        restored.details(comic('a').identity)?.summary.coverUrl,
        comic('a').coverUrl,
      );
      expect(restored.list('explore'), isNull);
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

    cache.retain({comic('old').identity.key});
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
    cache.retain({comic('a').identity.key});
    await cache.cover(comic('a'), 'v1', () async {
      calls++;
      return Uint8List.fromList([1]);
    });
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await cache.flush();
    final covers = await directory
        .list()
        .where((file) => RegExp(r'[/\\][0-9a-f]{64}$').hasMatch(file.path))
        .toList();
    expect(covers, isEmpty);
    expect(calls, 1);
  });

  // Retention spans independent durable records. Losing an owner must not
  // discard bytes still owned by another record; this uses SQLite and a fake source.
  test(
    'Business records promote shared bytes and only the last removal demotes',
    () async {
      final h = await UiSourceHarness.create();
      addTearDown(h.close);
      final directory = Directory('${h.directory.path}/cache');
      final cache = ComicCache(directory: directory);
      await cache.initialize();
      addTearDown(cache.close);
      final favorites = Favorites(FavoritesRepository(h.database));
      final history = History(HistoryRepository(h.database));
      final later = ReadLater(ReadLaterRepository(h.database));
      final downloads = DownloadService(
        DownloadsModel(
          DownloadsRepository(h.database),
          preferences: h.preferences,
        ),
        Directory('${h.directory.path}/downloads'),
        loadChapter: (_, _) async => throw StateError('Must not download'),
        loadCover: (_) async => throw StateError('Must not download'),
      );
      await downloads.initialize(monitorNetwork: false);
      addTearDown(downloads.close);
      final errors = <Object>[];
      final retention = ComicCacheRetention(
        cache,
        favorites: favorites,
        history: history,
        readLater: later,
        downloads: downloads,
        onError: (error, _) => errors.add(error),
      );
      addTearDown(retention.close);
      final summary = comic('a');
      await cache.cover(summary, 'v1', () async => Uint8List.fromList([1]));
      Future<void> disk(bool expected) async {
        for (var attempt = 0; attempt < 100; attempt++) {
          await cache.flush();
          final files = await directory
              .list()
              .where((f) => !f.path.endsWith('.json'))
              .toList();
          if (files.isNotEmpty == expected) return;
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        fail('Cover persistence did not become $expected');
      }

      final list = await favorites.createList('Saved');
      await favorites.add(
        [FavoriteItem(summary.identity, summary.title, summary: summary)],
        {list},
      );
      await disk(true);
      await later.add(summary);
      await history.save(
        comic: summary.identity,
        chapterId: 'chapter',
        chapterNumber: 1,
        hasMultipleChapters: false,
        title: 'chapter',
        summary: summary,
        pageCount: 1,
        position: const ReadingPosition(pageIndex: 0),
      );
      await downloads.enqueue(summary, [
        const ComicChapter(id: 'chapter', title: 'chapter', order: 0),
      ]);
      await favorites.remove([summary.identity]);
      await later.delete([summary.identity]);
      await history.delete([summary.identity]);
      await disk(true);
      await downloads.cancel(downloads.tasks.single.id);
      await disk(false);
      expect(cache.peekCover(summary, 'v1'), [1]);
      expect(errors, isEmpty);
    },
  );

  test('Session covers and snapshots never survive restart', () async {
    final directory = await Directory.systemTemp.createTemp('oho-session-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = ComicCache(directory: directory);
    await cache.initialize();
    cache.rememberDetails('source', comic('a').toJson());
    cache.putList('explore', 'source', {
      'items': ['a'],
    });
    await cache.cover(comic('a'), 'v1', () async => Uint8List.fromList([1]));
    expect(cache.peekCover(comic('a'), 'v1'), [1]);
    await cache.close();
    final restored = ComicCache(directory: directory);
    await restored.initialize();
    addTearDown(restored.close);
    expect(restored.details(comic('a').identity), isNull);
    expect(restored.list('explore'), isNull);
    expect(
      await directory.list().where((f) => !f.path.endsWith('.json')).toList(),
      isEmpty,
    );
    expect(
      await restored.cover(
        comic('a'),
        'v1',
        () async => Uint8List.fromList([2]),
      ),
      [2],
    );
  });

  test(
    'Promotion reuses bytes and removing the last owner demotes to session',
    () async {
      final directory = await Directory.systemTemp.createTemp('oho-promote-');
      addTearDown(() => directory.delete(recursive: true));
      final cache = ComicCache(directory: directory);
      await cache.initialize();
      cache.rememberDetails('source', comic('a').toJson());
      var calls = 0;
      Future<Uint8List> fetch() async => Uint8List.fromList([++calls]);
      await cache.cover(comic('a'), 'v1', fetch);
      cache.retain({comic('a').identity.key});
      await cache.flush();
      expect(
        await directory.list().where((f) => !f.path.endsWith('.json')).length,
        1,
      );
      expect(await cache.cover(comic('a'), 'v1', fetch), [1]);
      expect(calls, 1);
      cache.retain({});
      await cache.flush();
      expect(cache.peekCover(comic('a'), 'v1'), [1]);
      expect(
        await directory.list().where((f) => !f.path.endsWith('.json')).toList(),
        isEmpty,
      );
      await cache.close();
      final restored = ComicCache(directory: directory);
      await restored.initialize();
      addTearDown(restored.close);
      expect(restored.details(comic('a').identity), isNull);
    },
  );

  test(
    'Visible access slides expiry; peeking and unvisited entries do not',
    () async {
      final directory = await Directory.systemTemp.createTemp('oho-sliding-');
      addTearDown(() => directory.delete(recursive: true));
      var now = DateTime(2026);
      final cache = ComicCache(directory: directory, now: () => now);
      await cache.initialize();
      cache.retain({comic('a').identity.key, comic('b').identity.key});
      Future<Uint8List> fetch() async => Uint8List.fromList([1]);
      await cache.cover(comic('a'), 'v1', fetch);
      await cache.cover(comic('b'), 'v1', fetch);
      now = now.add(const Duration(days: 6));
      cache.touch(comic('a'), 'v1');
      expect(cache.peekCover(comic('b'), 'v1'), [1]);
      await cache.close();
      now = now.add(const Duration(days: 2));
      final restored = ComicCache(directory: directory, now: () => now);
      await restored.initialize();
      addTearDown(restored.close);
      expect(
        await restored.cover(
          comic('a'),
          'v1',
          () async => throw StateError('offline'),
        ),
        [1],
      );
      expect(
        await restored.cover(
          comic('b'),
          'v1',
          () async => Uint8List.fromList([2]),
        ),
        [2],
      );
    },
  );

  test(
    'Detail cache preserves omitted fields and isolates source identities',
    () async {
      final cache = ComicCache();
      addTearDown(cache.close);
      final identity = comic('a').identity;
      cache.rememberDetails('source', {
        ...comic('a').toJson(),
        'description': 'description',
        'status': 'ongoing',
      });
      cache.rememberDetails('source', {'id': 'a', 'title': 'new detail title'});
      expect(cache.details(identity)!.summary.title, 'new detail title');
      expect(cache.details(identity)!.summary.coverUrl, comic('a').coverUrl);
      expect(cache.details(identity)!.description, 'description');
      expect(cache.details(comic('a', source: 'other').identity), isNull);
      cache.rememberDetails('source', {'id': 'a', 'coverUrl': null});
      expect(cache.details(identity)!.summary.coverUrl, isNull);
      expect(cache.details(identity)!.description, 'description');
      expect(cache.details(identity)!.status, 'ongoing');
    },
  );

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
    cache.rememberDetails('source', comic('a').toJson());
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
    cache.rememberDetails('source', changed.toJson());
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
