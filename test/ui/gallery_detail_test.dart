import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_controller.dart';
import 'package:oho/ui/comic_detail/detail_thumbnail_tile.dart';
import 'package:oho/ui/downloads/chapter_download_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/local/local_page.dart';
import 'package:oho/ui/shared/comic_list.dart';
import 'package:oho/ui/shared/comic_rating.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';
import 'package:oho/ui/shared/comic_tags.dart';

import '../support/ui_source.dart';

const book = ComicSummary(
  sourceId: 'example.demo',
  id: 'b',
  title: 'Book',
  subtitle: '副标题',
  rating: ComicRating(value: 4.7, max: 5, count: 99),
);

class _Catalog extends ComicsService {
  _Catalog(this.h, this.png) : super(sources: h.sources);
  final UiSourceHarness h;
  final Uint8List png;
  @override
  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async {
    final chapter = await super.chapter(comic, chapterId);
    return _Pages(chapter.title, chapter.pageCount, png);
  }

  @override
  Future<DetailThumbnails?> thumbnails(ComicSummary summary) async {
    final plugin = await h.sources.load(summary.sourceId);
    if (!plugin.supports('getThumbnails')) return null;
    return DetailThumbnails(
      gallery: summary.readingMode == 'gallery',
      fetch: (cursor) async => await plugin.call('getThumbnails', {
        'comicId': summary.id,
        'cursor': cursor,
      }) as Map,
      read: (_) async => png,
    );
  }
}

class _Pages implements ReadingChapter {
  _Pages(this.title, this.pageCount, this.png);
  @override
  final String title;
  @override
  final int pageCount;
  final Uint8List png;
  @override
  Future<Uint8List> readPage(int index) async => png;
}

UiSourceRuntime runtime({bool gallery = true, bool thumbs = false}) {
  final r = UiSourceRuntime();
  r.declaration.addAll({
    'favorites': null,
    'explore': [],
    'readingMode': gallery ? 'gallery' : 'chapters',
    'methods': [
      'getComic',
      'resolveImage',
      if (gallery) 'getGallery' else ...['getChapters', 'getChapter'],
      if (thumbs) 'getThumbnails',
    ],
  });
  r.handlers['getComic'] = (_) => {
    'id': 'b',
    'title': 'Book',
    'readingMode': gallery ? 'gallery' : 'chapters',
    'description': '简介\n' * 50,
  };
  r.handlers['getGallery'] = (_) => {
    'title': 'Book',
    'pages': [
      for (var i = 0; i < 6; i++) {'id': '$i'},
    ],
  };
  r.handlers['getChapter'] = (_) => {
    'title': '真实章节',
    'pages': [
      for (var i = 0; i < 6; i++) {'id': '$i'},
    ],
  };
  r.handlers['getChapters'] = (_) => {
    'items': [
      {'id': 'c', 'title': '真实章节', 'order': 0},
    ],
    'nextCursor': null,
  };
  return r;
}

Future<void> drain(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  for (final gallery in [true, false]) {
    for (final failure in ['networkError', 'timeout', 'disabled', 'notFound']) {
      testWidgets(
        'Downloaded $gallery detail remains readable after $failure',
        (tester) async {
          await tester.runAsync(() async {
            final r = runtime(gallery: gallery);
            r.handlers['getComic'] = (_) =>
                throw SourceException(failure, 'offline');
            r.handlers['getChapters'] = (_) => throw const SourceException(
              'networkError',
              'offline directory',
            );
            final h = await UiSourceHarness.create(runtime: r);
            addTearDown(h.close);
            final png = Uint8List.fromList(
              img.encodePng(img.Image(width: 8, height: 8)),
            );
            final summary = ComicSummary.fromJson(book.sourceId, {
              ...book.toJson(),
              'readingMode': gallery ? 'gallery' : 'chapters',
            });
            final downloads = DownloadService(
              DownloadsModel(DownloadsRepository(h.database)),
              Directory('${h.directory.path}/offline'),
              loadChapter: (_, _) async => _Pages('Downloaded', 6, png),
              loadCover: (_) async => png,
            );
            await downloads.initialize(monitorNetwork: false);
            addTearDown(downloads.close);
            downloads.updateNetwork(connected: true, wifi: true);
            await downloads.enqueue(summary, [
              ComicChapter(
                id: gallery ? ComicsService.galleryUnitId : 'saved',
                title: 'Downloaded',
                order: 1,
              ),
            ]);
            await downloads.idle;
            if (failure == 'disabled') {
              await h.sources.setEnabled(book.sourceId, false);
            }
            if (failure == 'notFound') await h.sources.remove(book.sourceId);
            final catalog = ComicsService(
              sources: h.sources,
              downloads: downloads,
            );
            final history = History(HistoryRepository(h.database));
            final settings = await ReaderSettingsModel.load(h.preferences);
            addTearDown(settings.dispose);
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  sourceCatalogProvider.overrideWithValue(h.sources),
                  comicsProvider.overrideWithValue(catalog),
                  downloadsProvider.overrideWithValue(downloads),
                  historyProvider.overrideWithValue(history),
                  readerSettingsModelProvider.overrideWithValue(settings),
                ],
                child: MaterialApp(home: ComicDetailPage(summary: summary)),
              ),
            );
            await drain(tester);
            expect(find.textContaining('离线快照'), findsOneWidget);
            final controller = ProviderScope.containerOf(
              tester.element(find.byType(ComicDetailPage)),
            ).read(comicDetailControllerProvider(summary));
            final thumbs = controller.thumbnails!;
            expect(thumbs.items, hasLength(6));
            expect(await thumbs.bytes(thumbs.items.first), png);
            await controller.directory.loadAll();
            expect(controller.directory.items.map((c) => c.id), [
              gallery ? ComicsService.galleryUnitId : 'saved',
            ]);
            await tester.tap(find.text('开始阅读'));
            await drain(tester);
            final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
            expect(reader.onChooseChapter == null, gallery);
            reader.progress!.report(const ReadingPosition(pageIndex: 4));
            await reader.progress!.flush();
            await tester.pageBack();
            await drain(tester);
            await tester.tap(find.text('继续阅读'));
            await drain(tester);
            expect(
              tester
                  .widget<ReaderPage>(find.byType(ReaderPage))
                  .initialPosition
                  .pageIndex,
              4,
            );
            expect(
              (await history.find(summary.identity))!.chapterId,
              gallery ? ComicsService.galleryUnitId : 'saved',
            );
            expect(
              r.calls.where(
                (c) => [
                  'getChapters',
                  'getChapter',
                  'getGallery',
                  'resolveImage',
                  'getThumbnails',
                ].contains(c.$1),
              ),
              isEmpty,
            );
            await tester.pumpWidget(const SizedBox());
            await drain(tester);
          });
        },
      );
    }
  }
  for (final gallery in [true, false]) {
    testWidgets('Without downloads $gallery source failure remains blocking', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final r = runtime(gallery: gallery);
        r.handlers['getComic'] = (_) =>
            throw const SourceException('networkError', 'offline');
        final h = await UiSourceHarness.create(runtime: r);
        addTearDown(h.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceCatalogProvider.overrideWithValue(h.sources),
              comicsProvider.overrideWithValue(
                ComicsService(sources: h.sources),
              ),
              historyProvider.overrideWithValue(
                History(HistoryRepository(h.database)),
              ),
            ],
            child: const MaterialApp(home: ComicDetailPage(summary: book)),
          ),
        );
        await drain(tester);
        expect(find.textContaining('信息加载失败'), findsOneWidget);
        expect(find.textContaining('离线快照'), findsNothing);
        expect(find.text('开始阅读'), findsNothing);
        expect(find.text('重试'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await drain(tester);
      });
    });
    testWidgets(
      '${gallery ? 'Gallery' : 'Chapters'} detail retains actions, metadata and reading navigation',
      (tester) async {
        await tester.runAsync(() async {
          final r = runtime(gallery: gallery);
          if (!gallery) {
            r.handlers['getChapters'] = (args) => {
              'items': [
                for (
                  var i = args['cursor'] == null ? 0 : 10;
                  i < (args['cursor'] == null ? 10 : 11);
                  i++
                )
                  {'id': i == 0 ? 'c' : 'c$i', 'title': '章节$i', 'order': i},
              ],
              'nextCursor': args['cursor'] == null ? 'next' : null,
            };
          }
          final h = await UiSourceHarness.create(runtime: r);
          addTearDown(h.close);
          final png = Uint8List.fromList(
            img.encodePng(img.Image(width: 8, height: 8)),
          );
          final catalog = _Catalog(h, png);
          final history = History(HistoryRepository(h.database));
          final settings = await ReaderSettingsModel.load(h.preferences);
          addTearDown(settings.dispose);
          final downloads = DownloadService(
            DownloadsModel(DownloadsRepository(h.database)),
            Directory('${h.directory.path}/downloads'),
            loadChapter: catalog.chapter,
            loadCover: (_) async => png,
          );
          await downloads.initialize(monitorNetwork: false);
          addTearDown(downloads.close);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sourceCatalogProvider.overrideWithValue(h.sources),
                comicsProvider.overrideWithValue(catalog),
                historyProvider.overrideWithValue(history),
                downloadsProvider.overrideWithValue(downloads),
                readerSettingsModelProvider.overrideWithValue(settings),
              ],
              child: const MaterialApp(home: ComicDetailPage(summary: book)),
            ),
          );
          await drain(tester);
          expect(find.text('副标题'), findsOneWidget);
          expect(find.text('4.7/5 (99人)'), findsNothing);
          expect(find.byType(ComicRatingStars), findsOneWidget);
          expect(
            tester
                .widget<ComicRatingStars>(find.byType(ComicRatingStars))
                .stars,
            4.7,
          );
          expect(
            tester.getTopLeft(find.byType(ComicRatingStars)).dy,
            greaterThan(tester.getTopLeft(find.text('信息')).dy),
          );
          expect(find.text('开始阅读'), findsOneWidget);
          expect(find.text('预览'), findsNothing);
          expect(find.text('章节'), gallery ? findsNothing : findsOneWidget);
          final controller = ProviderScope.containerOf(
            tester.element(find.byType(ComicDetailPage)),
          ).read(comicDetailControllerProvider(book));
          expect(controller.ready, isTrue);
          if (!gallery) {
            expect(controller.directory.complete, isTrue);
            expect(controller.directory.items, hasLength(11));
            expect(controller.visibleChapters, hasLength(10));
          }
          expect(
            r.calls.where((c) => c.$1 == 'getChapter' || c.$1 == 'getGallery'),
            isEmpty,
          );
          await tester.tap(find.text('下载'));
          await drain(tester);
          if (gallery) {
            expect(find.byType(ChapterDownloadPage), findsNothing);
            expect(
              downloads.tasks.single.content.chapter.id,
              ComicsService.galleryUnitId,
            );
            expect(downloads.tasks.single.content.comic.readingMode, 'gallery');
          } else {
            expect(find.byType(ChapterDownloadPage), findsOneWidget);
            await tester.pageBack();
            await drain(tester);
          }
          await tester.tap(find.text('开始阅读'));
          await drain(tester);
          final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
          expect(reader.onChooseChapter == null, gallery);
          expect(reader.onNextChapter == null, gallery);
          reader.progress!.report(const ReadingPosition(pageIndex: 4));
          await reader.progress!.flush();
          await tester.pageBack();
          await drain(tester);
          expect(find.text('继续阅读'), findsOneWidget);
          await tester.tap(find.text('继续阅读'));
          await drain(tester);
          expect(
            tester
                .widget<ReaderPage>(find.byType(ReaderPage))
                .initialPosition
                .pageIndex,
            4,
          );
          if (gallery) {
            expect(
              r.calls.where(
                (c) => c.$1 == 'getChapters' || c.$1 == 'getChapter',
              ),
              isEmpty,
            );
          }
          await tester.pumpWidget(const SizedBox());
          await drain(tester);
        });
      },
    );
  }

  testWidgets(
    'Detail thumbnails paginate with retry, open exact page, reject out of range and preserve detail scroll',
    (tester) async {
      await tester.runAsync(() async {
        final r = runtime(thumbs: true);
        var fail = true;
        r.handlers['getThumbnails'] = (args) {
          if (args['cursor'] != null && fail) throw StateError('temporary');
          return {
            'items': [
              for (
                var i = args['cursor'] == null ? 0 : 9;
                i < (args['cursor'] == null ? 9 : 12);
                i++
              )
                {
                  'id': '$i',
                  'pageIndex': i == 11 ? 80 : i % 6,
                  'image': {'url': 'https://example.org/$i.png'},
                },
            ],
            'nextCursor': args['cursor'] == null ? 'next' : null,
          };
        };
        final h = await UiSourceHarness.create(runtime: r);
        addTearDown(h.close);
        final png = Uint8List.fromList(
          img.encodePng(img.Image(width: 8, height: 8)),
        );
        final settings = await ReaderSettingsModel.load(h.preferences);
        addTearDown(settings.dispose);
        final history = History(HistoryRepository(h.database));
        await history.save(
          comic: book.identity,
          summary: book,
          chapterId: ComicsService.galleryUnitId,
          chapterNumber: 1,
          hasMultipleChapters: false,
          title: 'Book',
          pageCount: 6,
          position: const ReadingPosition(pageIndex: 5),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceCatalogProvider.overrideWithValue(h.sources),
              comicsProvider.overrideWithValue(_Catalog(h, png)),
              historyProvider.overrideWithValue(history),
              readerSettingsModelProvider.overrideWithValue(settings),
            ],
            child: const MaterialApp(home: ComicDetailPage(summary: book)),
          ),
        );
        await drain(tester);
        expect(
          r.calls.where((c) => c.$1 == 'getGallery' || c.$1 == 'resolveImage'),
          isEmpty,
        );
        for (
          var i = 0;
          i < 8 && find.textContaining('缩略图加载失败').evaluate().isEmpty;
          i++
        ) {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -500),
          );
          await drain(tester);
        }
        expect(find.textContaining('缩略图加载失败'), findsOneWidget);
        fail = false;
        await tester.tap(find.text('重试').last);
        await drain(tester);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -600),
        );
        await drain(tester);
        final tiles = tester
            .widgetList<DetailThumbnailTile>(find.byType(DetailThumbnailTile))
            .toList();
        final target = tiles.firstWhere((tile) => tile.item.id == '10');
        final detailScroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels;
        final tileFinder = find.byKey(target.key!);
        final previewImage = tester
            .widget<Image>(
              find.descendant(of: tileFinder, matching: find.byType(Image)),
            )
            .image;
        final scroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        scroll.jumpTo(0);
        await drain(tester);
        expect(tileFinder, findsNothing);
        expect(
          (await previewImage.obtainCacheStatus(
            configuration: ImageConfiguration.empty,
          ))?.keepAlive,
          isTrue,
        );
        scroll.jumpTo(detailScroll);
        await tester.pump();
        expect(
          find.descendant(of: tileFinder, matching: find.byType(Image)),
          findsOneWidget,
        );
        target.onOpen(target.item);
        await drain(tester);
        expect(
          tester
              .widget<ReaderPage>(find.byType(ReaderPage))
              .initialPosition
              .pageIndex,
          4,
        );
        expect(
          tester.widget<ReaderPage>(find.byType(ReaderPage)).onChooseChapter,
          isNull,
        );
        await tester.pageBack();
        await drain(tester);
        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .pixels,
          detailScroll,
        );
        final invalid = tester
            .widgetList<DetailThumbnailTile>(find.byType(DetailThumbnailTile))
            .firstWhere((tile) => tile.item.id == '11');
        invalid.onOpen(invalid.item);
        await drain(tester);
        expect(find.byType(ReaderPage), findsNothing);
        expect(find.textContaining('超出范围'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await drain(tester);
      });
    },
  );

  testWidgets(
    'Chapter thumbnails require an explicit chapter and preserve chapter navigation',
    (tester) async {
      await tester.runAsync(() async {
        final r = runtime(gallery: false, thumbs: true);
        var fail = true;
        r.handlers['getThumbnails'] = (args) {
          if (args['cursor'] != null && fail) throw StateError('temporary');
          return {
            'items': [
              for (
                var i = args['cursor'] == null ? 0 : 9;
                i < (args['cursor'] == null ? 9 : 12);
                i++
              )
                {
                  'id': '$i',
                  'pageIndex': i == 11 ? 80 : i % 6,
                  'chapterId': 'c',
                  'image': {'url': 'https://example.org/$i.png'},
                },
            ],
            'nextCursor': args['cursor'] == null ? 'next' : null,
          };
        };
        final h = await UiSourceHarness.create(runtime: r);
        addTearDown(h.close);
        final png = Uint8List.fromList(
          img.encodePng(img.Image(width: 8, height: 8)),
        );
        final settings = await ReaderSettingsModel.load(h.preferences);
        addTearDown(settings.dispose);
        final history = History(HistoryRepository(h.database));
        await history.save(
          comic: book.identity,
          summary: book,
          chapterId: 'c',
          chapterNumber: 1,
          hasMultipleChapters: false,
          title: 'Book',
          pageCount: 6,
          position: const ReadingPosition(pageIndex: 5),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceCatalogProvider.overrideWithValue(h.sources),
              comicsProvider.overrideWithValue(_Catalog(h, png)),
              historyProvider.overrideWithValue(history),
              readerSettingsModelProvider.overrideWithValue(settings),
            ],
            child: const MaterialApp(home: ComicDetailPage(summary: book)),
          ),
        );
        await drain(tester);
        expect(
          r.calls.where((c) => c.$1 == 'getGallery' || c.$1 == 'resolveImage'),
          isEmpty,
        );
        for (
          var i = 0;
          i < 8 && find.textContaining('缩略图加载失败').evaluate().isEmpty;
          i++
        ) {
          await tester.drag(
            find.byType(CustomScrollView).first,
            const Offset(0, -500),
          );
          await drain(tester);
        }
        expect(find.textContaining('缩略图加载失败'), findsOneWidget);
        fail = false;
        await tester.tap(find.text('重试').last);
        await drain(tester);
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -600),
        );
        await drain(tester);
        final tiles = tester
            .widgetList<DetailThumbnailTile>(find.byType(DetailThumbnailTile))
            .toList();
        final target = tiles.firstWhere((tile) => tile.item.id == '10');
        final detailScroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels;
        target.onOpen(target.item);
        await drain(tester);
        expect(
          tester
              .widget<ReaderPage>(find.byType(ReaderPage))
              .initialPosition
              .pageIndex,
          4,
        );
        expect(
          tester.widget<ReaderPage>(find.byType(ReaderPage)).onChooseChapter,
          isNotNull,
        );
        await tester.pageBack();
        await drain(tester);
        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .pixels,
          detailScroll,
        );
        final invalid = tester
            .widgetList<DetailThumbnailTile>(find.byType(DetailThumbnailTile))
            .firstWhere((tile) => tile.item.id == '11');
        invalid.onOpen(invalid.item);
        await drain(tester);
        expect(find.byType(ReaderPage), findsNothing);
        expect(find.textContaining('超出范围'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await drain(tester);
      });
    },
  );

  testWidgets(
    'Published gallery opens from local list without a source and resumes offline pages',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create(runtime: runtime());
        addTearDown(h.close);
        final png = Uint8List.fromList(
          img.encodePng(img.Image(width: 8, height: 8)),
        );
        final settings = await ReaderSettingsModel.load(h.preferences);
        addTearDown(settings.dispose);
        final history = History(HistoryRepository(h.database));
        final gallery = ComicSummary.fromJson(book.sourceId, {
          ...book.toJson(),
          'readingMode': 'gallery',
        });
        final downloads = DownloadService(
          DownloadsModel(DownloadsRepository(h.database)),
          Directory('${h.directory.path}/offline'),
          loadChapter: (_, _) async => _Pages('Book', 6, png),
          loadCover: (_) async => png,
        );
        await downloads.initialize(monitorNetwork: false);
        addTearDown(downloads.close);
        downloads.updateNetwork(connected: true, wifi: true);
        await downloads.enqueue(gallery, [
          const ComicChapter(
            id: ComicsService.galleryUnitId,
            title: 'Book',
            order: 0,
          ),
        ]);
        await downloads.idle;
        await history.save(
          comic: gallery.identity,
          chapterId: ComicsService.galleryUnitId,
          chapterNumber: 1,
          hasMultipleChapters: false,
          title: 'Book',
          summary: gallery,
          pageCount: 6,
          position: const ReadingPosition(pageIndex: 3),
        );
        await h.sources.remove('example.demo');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              historyProvider.overrideWithValue(history),
              downloadsProvider.overrideWithValue(downloads),
              readerSettingsModelProvider.overrideWithValue(settings),
            ],
            child: const MaterialApp(home: LocalComicsPage()),
          ),
        );
        await drain(tester);
        expect(find.text('已下载'), findsNothing);
        expect(find.text('example.demo'), findsOneWidget);
        expect(find.text('4/6'), findsOneWidget);
        expect(find.text('副标题'), findsOneWidget);
        await tester.tap(find.text('Book'));
        await drain(tester);
        final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
        expect(reader.initialPosition.pageIndex, 3);
        expect(reader.onChooseChapter, isNull);
        expect(reader.onNextChapter, isNull);
        await tester.pageBack();
        await drain(tester);
        await tester.pumpWidget(const SizedBox());
        await drain(tester);
      });
    },
  );

  testWidgets(
    'Shared list and grid keep subtitle and use page-selected footer',
    (tester) async {
      final comic = ComicSummary.fromJson(book.sourceId, {
        ...book.toJson(),
        'rating': {'value': 7, 'max': 10},
        'footer': '174 likes',
        'badge': {'text': 'English', 'tagGroup': 'language'},
        'tags': [
          {'kind': 'genre', 'name': 'english', 'group': 'language'},
          {'kind': 'genre', 'name': '标签'},
        ],
      });
      for (final (grid, scale, source, hasMetadata) in [
        (false, 1.0, true, true),
        (false, 2.0, true, true),
        (false, 1.0, false, true),
        (false, 1.0, true, false),
        (true, 1.0, true, true),
      ]) {
        final entries = [
          ComicListEntry(
            id: 'b',
            title: 'A long comic title that needs two full lines to display',
            summary: hasMetadata
                ? comic
                : ComicSummary.fromJson(comic.sourceId, {
                    ...comic.toJson(),
                    'rating': null,
                    'footer': null,
                    'badge': null,
                  }),
            cover: const SizedBox(width: 90, height: 128),
            useSourceMetadata: source,
            badge: source ? null : 'Local',
            onOpen: () {},
          ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: grid
                    ? ComicGrid(entries: entries)
                    : MediaQuery(
                        data: MediaQueryData(
                          textScaler: TextScaler.linear(scale),
                        ),
                        child: SizedBox(
                          width: 320,
                          child: ComicList(entries: entries),
                        ),
                      ),
              ),
            ),
          ),
        );
        expect(find.text('副标题'), findsOneWidget);
        expect(find.text('标签'), findsOneWidget);
        expect(
          find.byType(ComicRatingStars),
          source && hasMetadata ? findsOneWidget : findsNothing,
        );
        if (source && hasMetadata) {
          expect(
            tester
                .widget<ComicRatingStars>(find.byType(ComicRatingStars))
                .stars,
            3.5,
          );
          expect(find.text('174 likes'), findsOneWidget);
          expect(find.text('English'), findsOneWidget);
          expect(find.text('english'), findsNothing);
          expect(find.text('7/10'), findsNothing);
          if (!grid) {
            expect(
              tester.widget<ComicTags>(find.byType(ComicTags)).maxLines,
              1,
            );
          }
        } else {
          expect(find.text('Local'), source ? findsNothing : findsOneWidget);
          expect(find.text('english'), findsOneWidget);
          expect(find.text('174 likes'), findsNothing);
        }
        final badge = find.byType(ComicSourceBadge);
        expect(badge, source && !hasMetadata ? findsNothing : findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
