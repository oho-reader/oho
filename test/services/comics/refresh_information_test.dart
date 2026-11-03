import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/repositories/comic_metadata.dart';
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/read_later.dart';
import 'package:oho/models/comics/metadata.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/read_later/read_later.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:oho/ui/comic_detail/comic_detail_controller.dart';

import '../../support/ui_source.dart';

class _Chapter implements ReadingChapter {
  @override
  String get title => 'Downloaded chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async => Uint8List.fromList([7]);
}

// Refresh replaces several durable snapshots and artwork. Exercise that boundary
// with a fake SourceRuntime and a loopback image server, never a real JS engine.
void main() {
  test('Refresh replaces same-URL artwork and snapshots without changing user state', () async {
    final h = await UiSourceHarness.create();
    addTearDown(h.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var imageRequests = 0;
    var imageBytes = [2, 3];
    server.listen((request) async {
      imageRequests++;
      request.response.add(imageBytes);
      await request.response.close();
    });
    final old = ComicSummary(
      sourceId: 'example.demo',
      id: 'a',
      title: 'Old',
      coverUrl: 'http://127.0.0.1:${server.port}/cover',
      subtitle: 'Old subtitle',
    );
    final cache = ComicCache(directory: Directory('${h.directory.path}/cache'));
    await cache.initialize();
    addTearDown(cache.close);
    cache.retain({old.identity.key});
    cache.remember(old.sourceId, {
      ...old.toJson(),
      'description': 'Old description',
    }, details: true);
    await cache.cover(old, '', () async => Uint8List.fromList([1]));
    final history = History(HistoryRepository(h.database));
    final later = ReadLater(ReadLaterRepository(h.database));
    final favorites = Favorites(FavoritesRepository(h.database));
    await history.save(
      comic: old.identity,
      chapterId: 'c',
      chapterNumber: 1,
      hasMultipleChapters: false,
      title: 'Chapter',
      summary: old,
      pageCount: 4,
      position: const ReadingPosition(pageIndex: 2, pageOffset: .4),
    );
    await later.add(old);
    final list = await favorites.createList('Saved');
    await favorites.add(
      [FavoriteItem(old.identity, old.title, summary: old)],
      {list},
    );
    final beforeHistory =
        (await h.database.select(h.database.readingHistory).get()).single;
    final beforeLater =
        (await h.database.select(h.database.readLaterComics).get()).single;
    final beforeFavorites = await favorites.load();
    final downloads = DownloadService(
      DownloadsModel(DownloadsRepository(h.database)),
      Directory('${h.directory.path}/downloads'),
      loadChapter: (_, _) async => _Chapter(),
      loadCover: (_) async => Uint8List.fromList([1]),
      validateImage: (_) async {},
    );
    await downloads.initialize(monitorNetwork: false);
    addTearDown(downloads.close);
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(old, [
      const ComicChapter(id: 'c', title: 'Chapter', order: 0),
    ]);
    await downloads.idle;
    expect(downloads.chapters, hasLength(1));
    h.runtime.calls.clear();
    h.runtime.handlers['getComic'] = (_) => {
      'id': 'a',
      'title': 'New',
      'coverUrl': old.coverUrl,
    };
    h.runtime.handlers['getChapters'] = (args) => {
      'items': [
        {
          'id': args['cursor'] == null ? 'c' : 'd',
          'title': 'New chapter',
          'order': args['cursor'] == null ? 0 : 1,
        },
      ],
      'nextCursor': args['cursor'] == null ? 'next' : null,
    };
    final catalog = ComicsService(
      sources: h.sources,
      cache: cache,
      downloads: downloads,
      saveRefreshedSummary: ComicMetadata(ComicMetadataRepository(h.database))
          .replace,
    );
    final oldKey = catalog.thumbnailKey(old);
    final result = await catalog.refreshInformation(old);
    expect(result.details.summary.title, 'New');
    expect(result.details.subtitle, isNull);
    expect(result.details.description, isNull);
    expect(result.directory.items.map((c) => c.id), ['c', 'd']);
    expect(imageRequests, 1);
    expect(await catalog.cover(old), [2, 3]);
    expect(
      cache.peekCover(
        result.details.summary,
        h.sources.model.categorySources.single.revision,
      ),
      [2, 3],
    );
    expect(catalog.thumbnailKey(old), isNot(oldKey));
    expect(cache.details(old.identity)!.description, isNull);
    final after =
        (await h.database.select(h.database.readingHistory).get()).single;
    expect(after.lastReadAtMicros, beforeHistory.lastReadAtMicros);
    expect(after.chapterId, beforeHistory.chapterId);
    expect(after.pageIndex, beforeHistory.pageIndex);
    expect(after.pageOffset, beforeHistory.pageOffset);
    expect(after.title, beforeHistory.title);
    expect((await history.find(old.identity))!.summary.title, 'New');
    expect((await later.watch().first).single.title, 'New');
    expect(
      (await h.database.select(h.database.readLaterComics).get())
          .single
          .addedAtMicros,
      beforeLater.addedAtMicros,
    );
    final saved = await favorites.load();
    expect(saved.memberships, beforeFavorites.memberships);
    expect(saved.comics.single.addedAt, beforeFavorites.comics.single.addedAt);
    expect(saved.summary(saved.comics.single).title, 'New');
    expect(await (await downloads.chapter(old.identity, 'c')).readPage(0), [7]);
    expect(
      h.runtime.calls.where(
        (c) => c.$1 == 'getChapter' || c.$1 == 'getGallery',
      ),
      isEmpty,
    );

    final snapshot = cache.details(old.identity);
    final key = catalog.thumbnailKey(old);
    h.runtime.handlers['getComic'] = (_) => {'id': 'a', 'title': 'Bad'};
    h.runtime.handlers['getChapters'] = (_) =>
        throw const SourceException('networkError', 'Failed');
    await expectLater(
      catalog.refreshInformation(old),
      throwsA(isA<SourceException>()),
    );
    expect(
      cache.details(old.identity)!.summary.toJson(),
      snapshot!.summary.toJson(),
    );
    expect(catalog.thumbnailKey(old), key);
    expect(await catalog.cover(old), [2, 3]);
    expect((await history.find(old.identity))!.summary.title, 'New');

    // An unsuccessful durable commit also restores the downloaded cover.
    imageBytes = [9];
    h.runtime.handlers['getComic'] = (_) => {
      'id': 'a',
      'title': 'Uncommitted',
      'coverUrl': old.coverUrl,
    };
    h.runtime.handlers['getChapters'] = (_) => {
      'items': [],
      'nextCursor': null,
    };
    final failing = ComicsService(
      sources: h.sources,
      cache: cache,
      downloads: downloads,
      saveRefreshedSummary: (_) async => throw StateError('Disk full'),
    );
    await expectLater(failing.refreshInformation(old), throwsStateError);
    expect(await catalog.cover(old), [2, 3]);
    expect(cache.details(old.identity)!.summary.title, 'New');
    expect((await history.find(old.identity))!.summary.title, 'New');
  });

  test('Failed refresh preserves a ready detail page and optional fields clear on success', () async {
    final h = await UiSourceHarness.create();
    addTearDown(h.close);
    const old = ComicSummary(sourceId: 'example.demo', id: 'a', title: 'Old');
    h.runtime.handlers['getComic'] = (_) => {
      'id': 'a',
      'title': 'Old',
      'description': 'Old description',
    };
    final cache = ComicCache();
    addTearDown(cache.close);
    var failCommit = false;
    final catalog = ComicsService(
      sources: h.sources,
      cache: cache,
      saveRefreshedSummary: (_) async {
        if (failCommit) throw StateError('Disk full');
      },
    );
    final controller = ComicDetailController(catalog, old);
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(controller.ready, isTrue);
    final directory = controller.directory;
    h.runtime.handlers['getComic'] = (_) => {'id': 'a', 'title': 'New'};
    failCommit = true;
    await expectLater(controller.refreshInformation(), throwsStateError);
    expect(controller.ready, isTrue);
    expect(controller.details.description, 'Old description');
    expect(controller.directory, same(directory));
    expect(controller.refreshingInformation, isFalse);
    expect(cache.details(old.identity)!.summary.title, 'Old');
    failCommit = false;
    await controller.refreshInformation();
    expect(controller.details.summary.title, 'New');
    expect(controller.details.description, isNull);
    expect(controller.directory, isNot(same(directory)));
  });

  test(
    'A late same-URL cover request cannot overwrite a manual replacement',
    () async {
      final cache = ComicCache();
      addTearDown(cache.close);
      const comic = ComicSummary(
        sourceId: 'source',
        id: 'a',
        title: 'A',
        coverUrl: 'https://example.org/cover',
      );
      cache.remember(comic.sourceId, comic.toJson());
      final started = Completer<void>();
      final stale = Completer<Uint8List>();
      final pending = cache.cover(comic, 'v1', () {
        started.complete();
        return stale.future;
      });
      await started.future;
      await cache.replaceDetails(
        ComicDetails(comic),
        'v1',
        Uint8List.fromList([2]),
      );
      stale.complete(Uint8List.fromList([1]));
      await pending;
      expect(cache.peekCover(comic, 'v1'), [2]);
      expect(
        await cache.cover(comic, 'v1', () async => throw StateError('Cached')),
        [2],
      );
    },
  );
}
