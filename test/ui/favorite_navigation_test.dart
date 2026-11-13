import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/preferences/favorite_preferences.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/favorites/favorite_navigation.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

import '../helpers/memory_preferences.dart';

const _comic = ComicSummary(sourceId: 'source', id: 'book', title: 'Book');

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings();
}

class _Chapter implements ChapterContent {
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 10;
  @override
  Future<Uint8List> readPage(int index) async => throw StateError('No image');
}

class _Catalog extends ComicRepository {
  final loaded = <String>[];
  int directoryRequests = 0;
  bool failDirectory = false;
  bool galleryRequested = false;

  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) {
    galleryRequested = gallery;
    return ChapterDirectory((_) async {
      directoryRequests++;
      if (failDirectory) throw StateError('Network unavailable');
      return {
        'items': [
          if (gallery)
            {'id': galleryChapterId, 'title': 'Gallery', 'order': 0}
          else ...[
            {'id': 'one', 'title': 'First chapter', 'order': 1},
            {'id': 'two', 'title': 'Second chapter', 'order': 2},
          ],
        ],
      };
    });
  }

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    loaded.add(chapterId);
    return _Chapter();
  }
}

class _Downloads implements DownloadRepository {
  _Downloads(this.ids);
  final List<String> ids;
  final loaded = <String>[];
  bool damaged = false;

  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) => [
    for (final id in ids)
      ChapterDownloadInfo(
        id,
        _comic,
        ChapterInfo(id: id, title: id, order: ids.indexOf(id)),
        10,
      ),
  ];

  @override
  ChapterDirectory directory(ComicIdentity comic) => ChapterDirectory(
    (_) async => {
      'items': [for (final item in forComic(comic)) item.chapter.toJson()],
    },
  );

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    loaded.add(chapterId);
    if (damaged) throw StateError('Damaged download');
    return _Chapter();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History implements HistoryRepository {
  _History(String chapterId)
    : previous = HistoryEntry(
        identity: _comic.identity,
        chapterId: chapterId,
        chapterNumber: 2,
        hasMultipleChapters: true,
        title: chapterId,
        pageCount: 10,
        position: const ReadingPosition(pageIndex: 3),
        lastReadAt: DateTime(2026),
      );
  final HistoryEntry previous;

  @override
  Future<HistoryEntry?> find(ComicIdentity comic) async => previous;

  @override
  Future<void> save({
    required ComicIdentity comic,
    required String chapterId,
    required int chapterNumber,
    required bool hasMultipleChapters,
    required String title,
    ComicSummary? summary,
    required int pageCount,
    required ReadingPosition position,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _mount(
  WidgetTester tester, {
  FavoriteOpenAction action = FavoriteOpenAction.menu,
  _Catalog? catalog,
  _Downloads? downloads,
  HistoryRepository? history,
  ComicSummary comic = _comic,
}) async {
  final store = MemoryPreferences();
  store.strings[FavoritePreferences.storageKey] = action.name;
  final navigation = FavoriteNavigation();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesStoreProvider.overrideWithValue(store),
        comicRepositoryProvider.overrideWithValue(catalog ?? _Catalog()),
        downloadRepositoryProvider.overrideWithValue(downloads),
        historyRepositoryProvider.overrideWithValue(history),
        readerSettingsProvider.overrideWith(_Settings.new),
      ],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => navigation.open(context, ref, comic),
                  child: const Text('Open'),
                ),
                TextButton(
                  onPressed: () => navigation.open(
                    context,
                    ref,
                    comic,
                    showActions: true,
                    position: const Offset(100, 100),
                  ),
                  child: const Text('Actions'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _closeReader(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets(
    'default menu does not load content and disables unavailable offline reading',
    (tester) async {
      final catalog = _Catalog();
      await _mount(tester, catalog: catalog);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('查看详情'), findsOneWidget);
      expect(find.text('阅读'), findsOneWidget);
      final offline = tester.widget<ListTile>(
        find.widgetWithText(ListTile, '离线阅读'),
      );
      expect(offline.enabled, isFalse);
      expect(catalog.directoryRequests, 0);
      expect(catalog.loaded, isEmpty);
    },
  );

  testWidgets(
    'online reading resumes history rather than forcing downloaded chapters',
    (tester) async {
      final catalog = _Catalog();
      final downloads = _Downloads(['one']);
      await _mount(
        tester,
        action: FavoriteOpenAction.read,
        catalog: catalog,
        downloads: downloads,
        history: _History('two'),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(catalog.loaded, ['two']);
      expect(downloads.loaded, isEmpty);
      expect(
        tester
            .widget<ReaderPage>(find.byType(ReaderPage))
            .initialPosition
            .pageIndex,
        3,
      );
      await _closeReader(tester);
    },
  );

  for (final saved in <String?>[null, 'missing', 'two']) {
    testWidgets('offline reading uses only local content with history $saved', (
      tester,
    ) async {
      final catalog = _Catalog()..failDirectory = true;
      final downloads = _Downloads(['one', 'two']);
      await _mount(
        tester,
        action: FavoriteOpenAction.offline,
        catalog: catalog,
        downloads: downloads,
        history: saved == null ? null : _History(saved),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(downloads.loaded, [saved == 'two' ? 'two' : 'one']);
      expect(catalog.loaded, isEmpty);
      expect(catalog.directoryRequests, 0);
      expect(
        tester
            .widget<ReaderPage>(find.byType(ReaderPage))
            .initialPosition
            .pageIndex,
        saved == 'two' ? 3 : 0,
      );
      await _closeReader(tester);
    });
  }

  testWidgets('offline default without downloads falls back to the menu', (
    tester,
  ) async {
    await _mount(
      tester,
      action: FavoriteOpenAction.offline,
      downloads: _Downloads([]),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(SimpleDialog), findsOneWidget);
    expect(find.byType(ReaderPage), findsNothing);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, '离线阅读')).enabled,
      isFalse,
    );
  });

  testWidgets('explicit actions override the configured default', (
    tester,
  ) async {
    await _mount(
      tester,
      action: FavoriteOpenAction.details,
      downloads: _Downloads(['one']),
    );
    await tester.tap(find.text('Actions'));
    await tester.pumpAndSettle();
    expect(find.text('查看详情'), findsOneWidget);
    expect(find.text('阅读'), findsOneWidget);
    expect(
      tester
          .widget<PopupMenuItem<FavoriteOpenAction>>(
            find.widgetWithText(PopupMenuItem<FavoriteOpenAction>, '离线阅读'),
          )
          .enabled,
      isTrue,
    );
    await tester.tap(find.text('离线阅读'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    await _closeReader(tester);
  });

  testWidgets('directory failures appear inside the reader and retry online', (
    tester,
  ) async {
    final catalog = _Catalog()..failDirectory = true;
    final downloads = _Downloads(['one']);
    await _mount(
      tester,
      action: FavoriteOpenAction.read,
      catalog: catalog,
      downloads: downloads,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(PageError), findsOneWidget);
    expect(downloads.loaded, isEmpty);
    catalog.failDirectory = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(catalog.directoryRequests, 2);
    await _closeReader(tester);
  });

  testWidgets(
    'damaged downloads report an error without skipping or going online',
    (tester) async {
      final catalog = _Catalog();
      final downloads = _Downloads(['one', 'two'])..damaged = true;
      await _mount(
        tester,
        action: FavoriteOpenAction.offline,
        catalog: catalog,
        downloads: downloads,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(PageError), findsOneWidget);
      expect(downloads.loaded, ['one']);
      expect(catalog.directoryRequests, 0);
      expect(catalog.loaded, isEmpty);
      downloads.damaged = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(downloads.loaded, ['one', 'one']);
      await _closeReader(tester);
    },
  );

  testWidgets('imported comics bypass defaults and menus', (tester) async {
    final catalog = _Catalog();
    await _mount(
      tester,
      action: FavoriteOpenAction.details,
      catalog: catalog,
      comic: const ComicSummary(sourceId: 'local', id: 'book', title: 'Local'),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(find.byType(SimpleDialog), findsNothing);
    expect(catalog.loaded, ['one']);
    await _closeReader(tester);
  });

  testWidgets('gallery reading does not require a chapter directory request', (
    tester,
  ) async {
    final catalog = _Catalog();
    await _mount(
      tester,
      action: FavoriteOpenAction.read,
      catalog: catalog,
      comic: const ComicSummary(
        sourceId: 'source',
        id: 'book',
        title: 'Gallery',
        readingMode: 'gallery',
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(catalog.galleryRequested, isTrue);
    expect(catalog.loaded, [galleryChapterId]);
    await _closeReader(tester);
  });
}
