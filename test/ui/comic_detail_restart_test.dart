import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings(preloadPages: 0);
}

class _Chapter implements ChapterContent {
  _Chapter(this.title);
  @override
  final String title;
  @override
  int get pageCount => 10;
  @override
  Future<Uint8List> readPage(int index) async => throw StateError('No image');
}

class _Comics extends ComicRepository {
  final opened = <String>[];

  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async => ComicDetails(
    summary,
    chapters: summary.readingMode == 'gallery'
        ? []
        : const [
            ChapterInfo(id: 'first', title: 'First', order: 0),
            ChapterInfo(id: 'second', title: 'Second', order: 1),
          ],
  );

  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory(
        (_) async => {
          'items': gallery
              ? [
                  {'id': galleryChapterId, 'title': 'Gallery', 'order': 0},
                ]
              : [
                  {'id': 'first', 'title': 'First', 'order': 0},
                  {'id': 'second', 'title': 'Second', 'order': 1},
                ],
          'nextCursor': null,
        },
      );

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    opened.add(chapterId);
    return _Chapter(chapterId);
  }
}

Future<(_Comics, HistoryRepository)> _mount(
  WidgetTester tester,
  ComicSummary comic, {
  bool previouslyRead = true,
}) async {
  final database = AppDatabase.withExecutor(NativeDatabase.memory());
  addTearDown(database.close);
  final history = HistoryRepository(HistoryStore(database));
  if (previouslyRead) {
    await tester.runAsync(
      () => history.save(
        comic: comic.identity,
        chapterId: comic.readingMode == 'gallery' ? galleryChapterId : 'second',
        chapterNumber: comic.readingMode == 'gallery' ? 1 : 2,
        hasMultipleChapters: comic.readingMode != 'gallery',
        title: 'Saved chapter',
        summary: comic,
        pageCount: 10,
        position: const ReadingPosition(pageIndex: 5, pageOffset: .25),
      ),
    );
  }
  final comics = _Comics();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        comicRepositoryProvider.overrideWithValue(comics),
        historyRepositoryProvider.overrideWithValue(history),
        readerSettingsProvider.overrideWith(_Settings.new),
      ],
      child: MaterialApp(home: ComicDetailPage(summary: comic)),
    ),
  );
  await tester.pumpAndSettle();
  return (comics, history);
}

void main() {
  const comic = ComicSummary(sourceId: 'site', id: 'comic', title: 'Comic');

  testWidgets('unread comics do not offer restart', (tester) async {
    await _mount(tester, comic, previouslyRead: false);
    expect(find.text('从头开始'), findsNothing);
    expect(find.text('开始阅读'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final gallery in [false, true]) {
    for (final restart in [true, false]) {
      testWidgets(
        'detail reading respects restart: $restart, gallery: $gallery',
        (tester) async {
          final summary = gallery
              ? const ComicSummary(
                  sourceId: 'site',
                  id: 'gallery',
                  title: 'Gallery',
                  readingMode: 'gallery',
                )
              : comic;
          final (comics, history) = await _mount(tester, summary);
          final restartButton = find.widgetWithText(OutlinedButton, '从头开始');
          final laterButton = find.widgetWithText(OutlinedButton, '稍后再看');
          expect(restartButton, findsOneWidget);
          expect(
            tester.getTopLeft(restartButton).dx,
            lessThan(tester.getTopLeft(laterButton).dx),
          );
          if (!gallery) {
            final container = ProviderScope.containerOf(
              tester.element(find.byType(ComicDetailPage)),
            );
            await container
                .read(comicDetailViewModelProvider(summary))
                .toggleOrder();
            await tester.pumpAndSettle();
          }
          await tester.tap(restart ? restartButton : find.text('继续阅读'));
          await tester.pumpAndSettle();
          final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
          expect(comics.opened, [
            gallery ? galleryChapterId : (restart ? 'first' : 'second'),
          ]);
          expect(reader.initialPosition.pageIndex, restart ? 0 : 5);
          expect(reader.initialPosition.pageOffset, restart ? 0 : .25);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          if (restart) {
            final previous = await tester.runAsync(
              () => history.find(summary.identity),
            );
            expect(previous?.pageIndex, 0);
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        },
      );
    }
  }
}
