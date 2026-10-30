import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/history/history_page.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/shared/comic_cover.dart';
import 'package:oho/ui/shared/content_controller.dart';

import '../../support/reader_settings.dart';

const _title = 'Aya Sugimoto - Seductive';
const _summary = ComicSummary(
  sourceId: 'alpha',
  id: 'archive',
  title: _title,
  coverUrl: 'https://example.test/cover.png',
);
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _OnlineComics extends ComicsService {
  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async => ComicDetails(_summary);
  @override
  Future<Uint8List> cover(ComicSummary summary) async => _png;
  @override
  ComicDirectoryService directory(ComicIdentity comic) => ComicDirectoryService(
    (_) async => {
      'items': [
        {'id': 'main', 'title': _title, 'order': 1},
      ],
      'nextCursor': null,
    },
  );
  @override
  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async =>
      _Chapter();
}

class _CoverlessComics extends ComicsService {
  static const summary = ComicSummary(
    sourceId: 'alpha',
    id: 'coverless',
    title: 'No cover',
  );

  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async => ComicDetails(_CoverlessComics.summary);

  @override
  ComicDirectoryService directory(ComicIdentity comic) =>
      _OnlineComics().directory(comic);

  @override
  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async =>
      _Chapter();
}

class _Chapter implements ReadingChapter {
  @override
  String get title => '正文';
  @override
  int get pageCount => 2;
  @override
  Future<Uint8List> readPage(int index) async => _png;
}

void main() {
  late AppDatabase database;
  late History history;
  late ReaderSettingsModel settings;
  setUp(() async {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    history = History(HistoryRepository(database));
    settings = await createReaderSettings();
  });
  tearDown(() async {
    await database.close();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  for (final entry in [
    ('History', const HistoryPage()),
    ('Favorites', const FavoritesPage()),
  ]) {
    testWidgets(
      '${entry.$1} opens a coverless comic and resumes reading with placeholders',
      (tester) async {
        final comics = _CoverlessComics();
        const summary = _CoverlessComics.summary;
        final favorites = Favorites(FavoritesRepository(database));
        final list = await favorites.createList('Saved');
        await favorites.add(
          [FavoriteItem(summary.identity, summary.title)],
          {list},
        );
        await history.save(
          comic: summary.identity,
          chapterId: 'main',
          title: '正文',
          summary: summary,
          pageCount: 2,
          position: const ReadingPosition(pageIndex: 1),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              comicsProvider.overrideWithValue(comics),
              readingContentProvider.overrideWith((_) async => comics),
              historyProvider.overrideWithValue(history),
              favoritesProvider.overrideWithValue(favorites),
              readerSettingsModelProvider.overrideWithValue(settings),
            ],
            child: MaterialApp(home: entry.$2),
          ),
        );
        try {
          await settle(tester);
          expect(
            tester.widget<ComicCover>(find.byType(ComicCover)).image,
            isNull,
          );
          await tester.tap(find.text(summary.title));
          await settle(tester);
          expect(find.byType(ComicDetailPage), findsOneWidget);
          expect(
            tester.widget<ComicCover>(find.byType(ComicCover)).image,
            isNull,
          );
          expect(find.textContaining('暂无封面'), findsNothing);
          await tester.tap(find.text('继续阅读'));
          await settle(tester);
          expect(find.byType(ReaderPage), findsOneWidget);
          expect(find.text('2 / 2'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await settle(tester);
        }
      },
    );
  }

  for (final symptom in ['comic title', 'cover thumbnail']) {
    testWidgets(
      'online history shows $symptom after reading a chapter named 正文',
      (tester) async {
        final comics = _OnlineComics();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              comicsProvider.overrideWithValue(comics),
              readingContentProvider.overrideWith((_) async => comics),
              historyProvider.overrideWithValue(history),
              readerSettingsModelProvider.overrideWithValue(settings),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      TextButton(
                        onPressed: () => openComicDetail(context, _summary),
                        child: const Text('详情入口'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const HistoryPage(),
                          ),
                        ),
                        child: const Text('历史入口'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        try {
          await tester.tap(find.text('详情入口'));
          await settle(tester);
          expect(find.byType(Image), findsOneWidget);
          await tester.tap(find.text('开始阅读'));
          await settle(tester);
          expect(find.byType(ReaderPage), findsOneWidget);
          await tester.pageBack();
          await settle(tester);
          await tester.pageBack();
          await settle(tester);
          await tester.tap(find.text('历史入口'));
          await settle(tester);
          if (symptom == 'comic title') {
            expect(find.text(_title), findsOneWidget);
            expect(find.text('正文'), findsNothing);
          } else {
            expect(
              tester.widget<ComicCover>(find.byType(ComicCover)).image,
              isNotNull,
            );
            expect(find.byType(Image), findsOneWidget);
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await settle(tester);
        }
      },
    );
  }
}
