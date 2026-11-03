import 'dart:typed_data';
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/read_later.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/read_later/read_later.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:oho/services/reader/reader.dart';

import '../../support/ui_source.dart';

const summary = ComicSummary(
  sourceId: 'example.demo',
  id: 'b',
  title: 'Book',
  subtitle: '原始副标题',
  rating: ComicRating(value: 8.2, max: 10, count: 17),
  readingMode: 'gallery',
);
Map<String, Object?> thumb(String id, int page, {String? chapter}) => {
  'id': id,
  'pageIndex': page,
  'chapterId': ?chapter,
  'image': {'url': 'https://example.org/sprite.png'},
};
UiSourceRuntime galleryRuntime() {
  final runtime = UiSourceRuntime();
  runtime.declaration.addAll({
    'favorites': null,
    'explore': [],
    'readingMode': 'gallery',
    'methods': ['getComic', 'getGallery', 'resolveImage'],
  });
  runtime.handlers['getComic'] = (_) => {'id': 'b', 'title': 'Book'};
  runtime.handlers['getGallery'] = (args) {
    expect(args, {'comicId': 'b'});
    return {
      'title': 'Book',
      'pages': [
        {'id': 'p0'},
        {'id': 'p1'},
        {'id': 'p2'},
      ],
    };
  };
  return runtime;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Gallery sessions persist page progress; explicit thumbnail overrides history without clamping; snapshots survive offline download', () async {
    final h = await UiSourceHarness.create(runtime: galleryRuntime());
    addTearDown(h.close);
    final catalog = ComicsService(sources: h.sources);
    final history = History(HistoryRepository(h.database));
    final later = ReadLater(ReadLaterRepository(h.database));
    await later.add(summary);
    expect((await later.watch().first).single.toJson(), summary.toJson());
    final directory = catalog.directory(summary.identity, gallery: true);
    Future<ReadingSession> prepare({int? page}) => ReadingSession.prepare(
      comic: summary.identity,
      summary: summary,
      history: history,
      explicitChapterId: page == null ? null : ComicsService.galleryUnitId,
      explicitPageIndex: page,
      directory: directory,
      loadChapter: (id) => catalog.chapter(summary.identity, id),
    );
    final first = await prepare();
    expect(first.position.pageIndex, 0);
    first.progress.report(const ReadingPosition(pageIndex: 2));
    await first.progress.flush();
    expect((await history.find(summary.identity))!.progressLabel, '3/3');
    expect((await prepare()).position.pageIndex, 2);
    expect((await prepare(page: 1)).position.pageIndex, 1);
    await expectLater(prepare(page: 3), throwsA(isA<SourceException>()));
    await expectLater(prepare(page: -1), throwsA(isA<SourceException>()));
    expect(
      (await history.find(summary.identity))!.summary.toJson(),
      summary.toJson(),
    );
    expect(
      h.runtime.calls.where(
        (c) => c.$1 == 'getChapters' || c.$1 == 'getChapter',
      ),
      isEmpty,
    );
    final downloads = DownloadService(
      DownloadsModel(DownloadsRepository(h.database)),
      Directory("${h.directory.path}/downloads"),
      loadCover: (_) async => null,
      loadChapter: (_, _) async => _Chapter(),
      validateImage: (_) async {},
    );
    await downloads.initialize(monitorNetwork: false);
    addTearDown(downloads.close);
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(summary, [
      const ComicChapter(
        id: ComicsService.galleryUnitId,
        title: 'Book',
        order: 0,
      ),
    ]);
    await downloads.idle;
    final stored = downloads.chapters.single;
    final decoded = DownloadContent.decode(
      stored.id,
      stored.metadata,
      stored.pageCount,
    );
    expect(decoded.comic.toJson(), summary.toJson());
    final offline = ComicsService(downloads: downloads);
    final resumed = await ReadingSession.prepare(
      comic: summary.identity,
      summary: decoded.comic,
      directory: downloads.directory(summary.identity),
      history: history,
      loadChapter: (id) => offline.chapter(summary.identity, id),
    );
    expect(resumed.position.pageIndex, 2);
    expect(await resumed.chapter.readPage(2), [3]);
    await expectLater(
      ReadingSession.prepare(
        comic: summary.identity,
        directory: ComicDirectoryService(
          (_) async => {'items': [], 'nextCursor': null},
        ),
        explicitChapterId: 'missing',
        explicitPageIndex: 0,
        loadChapter: (_) async => _Chapter(),
      ),
      throwsA(isA<SourceException>()),
    );
  });

  for (final gallery in [true, false]) {
    test(
      'Published $gallery snapshot uses local thumbnails and a complete offline-only directory',
      () async {
        final r = galleryRuntime();
        r.declaration['readingMode'] = gallery ? 'gallery' : 'chapters';
        r.declaration['methods'] = [
          'getComic',
          'getChapters',
          'getChapter',
          'getGallery',
          'resolveImage',
        ];
        final h = await UiSourceHarness.create(runtime: r);
        addTearDown(h.close);
        final comic = ComicSummary.fromJson(summary.sourceId, {
          ...summary.toJson(),
          'readingMode': gallery ? 'gallery' : 'chapters',
        });
        final downloads = DownloadService(
          DownloadsModel(DownloadsRepository(h.database)),
          Directory('${h.directory.path}/published'),
          loadCover: (_) async => null,
          loadChapter: (_, _) async => _Chapter(),
          validateImage: (_) async {},
        );
        await downloads.initialize(monitorNetwork: false);
        addTearDown(downloads.close);
        downloads.updateNetwork(connected: true, wifi: true);
        await downloads.enqueue(comic, [
          if (gallery)
            const ComicChapter(
              id: ComicsService.galleryUnitId,
              title: 'Book',
              order: 0,
            )
          else ...[
            const ComicChapter(id: 'first', title: 'First', order: 1),
            const ComicChapter(id: 'saved', title: 'Saved', order: 2),
          ],
        ]);
        await downloads.idle;
        final catalog = ComicsService(sources: h.sources, downloads: downloads);
        final history = History(HistoryRepository(h.database));
        final chapterId = gallery ? ComicsService.galleryUnitId : 'saved';
        await history.save(
          comic: comic.identity,
          summary: comic,
          chapterId: chapterId,
          chapterNumber: gallery ? 1 : 2,
          hasMultipleChapters: !gallery,
          title: 'Saved',
          pageCount: 3,
          position: const ReadingPosition(pageIndex: 2),
        );
        for (final failure in [
          'networkError',
          'timeout',
          'disabled',
          'notFound',
        ]) {
          if (failure == 'disabled') {
            await h.sources.setEnabled(comic.sourceId, false);
          }
          if (failure == 'notFound') await h.sources.remove(comic.sourceId);
          r.handlers['getComic'] = (_) =>
              throw SourceException(failure, 'unavailable');
          final details = await catalog.details(comic);
          expect(details.offline, true);
          expect(details.sourceError!.code, failure);
          expect(details.summary.toJson(), comic.toJson());
          expect(details.summary.toJson().containsKey('offline'), false);
          final directory = downloads.directory(comic.identity);
          await directory.loadAll();
          expect(
            directory.items.map((c) => c.id),
            gallery ? [ComicsService.galleryUnitId] : ['first', 'saved'],
          );
          expect(directory.complete, true);
          final resumed = await ReadingSession.prepare(
            comic: comic.identity,
            summary: details.summary,
            history: history,
            directory: directory,
            resumePolicy: ReadingResumePolicy.firstAvailableChapter,
            loadChapter: (id) => catalog.chapter(comic.identity, id),
          );
          expect(resumed.chapterId, chapterId);
          expect(resumed.position.pageIndex, 2);
          expect(await resumed.chapter.readPage(2), [3]);
          resumed.progress.report(const ReadingPosition(pageIndex: 2));
          await resumed.progress.flush();
          final saved = (await history.find(comic.identity))!;
          expect(saved.chapterNumber, gallery ? 1 : 2);
          expect(saved.hasMultipleChapters, !gallery);
          expect(saved.progressLabel, gallery ? '3/3' : '2 · 3/3');
          final thumbs = (await catalog.thumbnails(details.summary))!;
          await thumbs.loadNext();
          expect(thumbs.items.length, gallery ? 3 : 6);
          expect(await thumbs.bytes(thumbs.items.first), [1]);
          thumbs.dispose();
        }
        expect(
          r.calls.where(
            (c) => [
              'getChapters',
              'getChapter',
              'getGallery',
              'resolveImage',
            ].contains(c.$1),
          ),
          isEmpty,
        );
      },
    );
  }

  test('Online chapter directory stays complete despite partial downloads; failed source metadata is never silently accepted', () async {
    final r = galleryRuntime();
    r.declaration['readingMode'] = 'chapters';
    r.declaration['methods'] = [
      'getComic',
      'getChapters',
      'getChapter',
      'resolveImage',
    ];
    r.handlers['getChapters'] = (_) => {
      'items': [
        {'id': 'local', 'title': 'Local', 'order': 0},
        {'id': 'remote', 'title': 'Remote', 'order': 1},
      ],
      'nextCursor': null,
    };
    final h = await UiSourceHarness.create(runtime: r);
    addTearDown(h.close);
    final comic = ComicSummary.fromJson(summary.sourceId, {
      ...summary.toJson(),
      'readingMode': 'chapters',
    });
    final downloads = DownloadService(
      DownloadsModel(DownloadsRepository(h.database)),
      Directory('${h.directory.path}/partial'),
      loadCover: (_) async => null,
      loadChapter: (_, _) async => _Chapter(),
      validateImage: (_) async {},
    );
    await downloads.initialize(monitorNetwork: false);
    addTearDown(downloads.close);
    downloads.updateNetwork(connected: true, wifi: true);
    await downloads.enqueue(comic, [
      const ComicChapter(id: 'local', title: 'Local', order: 0),
    ]);
    await downloads.idle;
    final catalog = ComicsService(sources: h.sources, downloads: downloads);
    expect((await catalog.details(comic)).offline, false);
    final directory = catalog.directory(comic.identity);
    await directory.loadAll();
    expect(directory.items.map((c) => c.id), ['local', 'remote']);
    final noDownload = ComicsService(sources: h.sources);
    for (final data in [
      {'id': 'b', 'title': 'Book', 'subtitle': 123},
      {
        'id': 'b',
        'title': 'Book',
        'rating': {'value': 9, 'max': 5},
      },
      {'id': 'wrong', 'title': 'Book'},
    ]) {
      r.handlers['getComic'] = (_) => data;
      await expectLater(
        noDownload.details(comic),
        throwsA(
          isA<SourceException>().having((e) => e.code, 'code', 'invalidData'),
        ),
      );
      final result = await catalog.details(comic);
      expect(result.offline, true);
      expect(result.sourceError!.code, 'invalidData');
      expect(result.summary.toJson(), comic.toJson());
    }
    r.handlers['getComic'] = (_) =>
        throw const SourceException('networkError', 'offline');
    await expectLater(
      noDownload.details(comic),
      throwsA(
        isA<SourceException>().having((e) => e.code, 'code', 'networkError'),
      ),
    );
    final history = History(HistoryRepository(h.database));
    await history.save(
      comic: comic.identity,
      summary: comic,
      chapterId: 'remote',
      chapterNumber: 2,
      hasMultipleChapters: true,
      title: 'Remote',
      pageCount: 3,
      position: const ReadingPosition(pageIndex: 2),
    );
    final session = await ReadingSession.prepare(
      comic: comic.identity,
      summary: comic,
      history: history,
      directory: downloads.directory(comic.identity),
      resumePolicy: ReadingResumePolicy.firstAvailableChapter,
      loadChapter: (id) => catalog.chapter(comic.identity, id),
    );
    expect(session.chapterId, 'local');
    expect(session.position.pageIndex, 0);
  });

  test('Optional thumbnails absent never fetch body; paginated failures retry atomically; duplicate and cyclic data stay controlled', () async {
    final h = await UiSourceHarness.create(runtime: galleryRuntime());
    addTearDown(h.close);
    expect(await ComicsService(sources: h.sources).thumbnails(summary), isNull);
    expect(
      h.runtime.calls.where(
        (c) => c.$1 == 'resolveImage' || c.$1 == 'getGallery',
      ),
      isEmpty,
    );
    var fail = true;
    var duplicate = false;
    var cycle = false;
    final cursors = <String?>[];
    final thumbs = DetailThumbnails(
      gallery: true,
      read: (_) async => Uint8List(0),
      fetch: (cursor) async {
        cursors.add(cursor);
        if (cursor == null) {
          return {
            'items': [thumb('a', 0)],
            'nextCursor': 'one',
          };
        }
        if (fail) throw StateError('network');
        return {
          'items': [
            thumb(
              duplicate
                  ? 'a'
                  : cursor == 'one'
                  ? 'b'
                  : 'c',
              1,
            ),
          ],
          'nextCursor': cycle
              ? 'one'
              : cursor == 'one'
              ? 'two'
              : null,
        };
      },
    );
    addTearDown(thumbs.dispose);
    await thumbs.loadNext();
    await thumbs.loadNext();
    expect(thumbs.error, isNotNull);
    expect(thumbs.items, hasLength(1));
    fail = false;
    duplicate = true;
    await thumbs.loadNext();
    expect(thumbs.error, isA<SourceException>());
    duplicate = false;
    await thumbs.loadNext();
    expect(thumbs.items, hasLength(2));
    cycle = true;
    await thumbs.loadNext();
    expect(thumbs.error, isA<SourceException>());
    expect(thumbs.items, hasLength(2));
    cycle = false;
    await thumbs.loadNext();
    expect(thumbs.complete, true);
    expect(cursors, [null, 'one', 'one', 'one', 'two', 'two']);
    for (final data in [thumb('a', 0), thumb('a', -1, chapter: 'c')]) {
      final invalid = DetailThumbnails(
        gallery: false,
        fetch: (_) async => {
          'items': [data],
          'nextCursor': null,
        },
        read: (_) async => Uint8List(0),
      );
      await invalid.loadNext();
      expect(invalid.items, isEmpty);
      expect(invalid.error, isA<SourceException>());
      invalid.dispose();
    }
  });

  testWidgets(
    'Sprite crops use original pixels and one shared transfer; cache is bounded, concurrency limited and disposal stops queued work',
    (tester) async {
      await tester.runAsync(() async {
        final sprite = img.Image(width: 4, height: 2);
        img.fillRect(
          sprite,
          x1: 0,
          y1: 0,
          x2: 1,
          y2: 1,
          color: img.ColorRgb8(255, 0, 0),
        );
        img.fillRect(
          sprite,
          x1: 2,
          y1: 0,
          x2: 3,
          y2: 1,
          color: img.ColorRgb8(0, 0, 255),
        );
        final encoded = Uint8List.fromList(img.encodePng(sprite));
        var reads = 0;
        var active = 0;
        var peak = 0;
        final thumbnails = DetailThumbnails(
          gallery: true,
          fetch: (_) async => {'items': [], 'nextCursor': null},
          read: (request) async {
            reads++;
            active++;
            if (active > peak) peak = active;
            await Future<void>.delayed(const Duration(milliseconds: 1));
            active--;
            return encoded;
          },
        );
        ComicThumbnailTarget target(
          String id,
          int x, {
          String url = 'https://example.org/sprite.png',
        }) => ComicThumbnailTarget({
          ...thumb(id, 0),
          'image': {
            'url': url,
            'headers': {'Referer': 'https://example.org'},
            'crop': {'x': x, 'y': 0, 'width': 2, 'height': 2},
          },
        });
        final images = await Future.wait([
          thumbnails.bytes(target('a', 0)),
          thumbnails.bytes(target('b', 2)),
        ]);
        expect(reads, 1);
        Uint8List? cached;
        thumbnails.bytes(target('a', 0)).then((value) => cached = value);
        expect(identical(cached, images[0]), isTrue);
        final red = img.decodePng(images[0])!;
        final blue = img.decodePng(images[1])!;
        expect(red.width, 2);
        expect(red.getPixel(0, 0).r, 255);
        expect(blue.getPixel(0, 0).b, 255);
        await expectLater(
          thumbnails.bytes(target('outside', 3)),
          throwsA(isA<SourceException>()),
        );
        await Future.wait([
          for (var i = 0; i < 20; i++)
            thumbnails.bytes(target('$i', 0, url: 'https://example.org/$i')),
        ]);
        expect(peak, lessThanOrEqualTo(3));
        final count = reads;
        expect(
          identical(await thumbnails.bytes(target('a', 0)), images[0]),
          isTrue,
        );
        expect(reads, count);
        thumbnails.invalidate(target('a', 0));
        await thumbnails.bytes(target('a', 0));
        expect(reads, count + 1);
        await Future.wait([
          for (var i = 0; i < 128; i++)
            thumbnails.bytes(
              target('evict$i', 0, url: 'https://example.org/evict$i'),
            ),
        ]);
        final afterEviction = reads;
        await thumbnails.bytes(target('a', 0));
        expect(reads, afterEviction + 1);
        thumbnails.dispose();
        await expectLater(thumbnails.bytes(target('a', 0)), throwsStateError);
        final gate = Completer<void>();
        var started = 0;
        final disposable = DetailThumbnails(
          gallery: true,
          fetch: (_) async => {'items': [], 'nextCursor': null},
          read: (_) async {
            started++;
            await gate.future;
            return encoded;
          },
        );
        final queued = [
          for (var i = 0; i < 9; i++)
            disposable
                .bytes(
                  ComicThumbnailTarget(
                    thumb('$i', i)
                      ..['image'] = {'url': 'https://example.org/$i'},
                  ),
                )
                .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        ];
        await Future<void>.delayed(Duration.zero);
        expect(started, 3);
        disposable.dispose();
        gate.complete();
        await Future.wait(queued);
        expect(started, 3);
      });
    },
  );
}

class _Chapter implements ReadingChapter {
  @override
  String get title => 'Book';
  @override
  int get pageCount => 3;
  @override
  Future<Uint8List> readPage(int index) async =>
      Uint8List.fromList([index + 1]);
}
