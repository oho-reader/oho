import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/read_later.dart';
import 'package:oho/models/read_later/read_later.dart';
import 'package:oho/ui/read_later/read_later_page.dart';
import 'package:oho/database/repositories/local.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';

import '../support/explore_fixture.dart';
import '../support/local_archive.dart';
import '../support/reader_settings.dart';

class _Catalog extends ComicsService {
  _Catalog(SourceService sources) : super(sources: sources);
  bool failDetails = false;
  bool failChapters = false;
  bool removed = false;
  String? missingChapterId;
  int pages = 0;
  bool grouped = false;
  String? description = 'Description';
  String chapterPrefix = 'Chapter';
  final opened = <String>[];
  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async {
    if (failDetails) throw StateError('detail offline');
    return ComicDetails.merge(summary, {
      'id': summary.id,
      'title': 'Full title',
      'description': description,
      'status': '连载中',
      'tags': [
        {'kind': 'author', 'group': '创作者', 'name': 'Author'},
        {'kind': 'genre', 'group': '主题', 'name': 'Adventure'},
      ],
    });
  }

  @override
  ComicDirectoryService directory(ComicIdentity comic) =>
      ComicDirectoryService((cursor) async {
        if (failChapters) throw StateError('chapter offline');
        pages++;
        final start = cursor == null ? 1 : int.parse(cursor);
        return {
          'items': [
            for (var i = start; i < start + 10 && i <= 25; i++)
              {
                'id': '$i',
                'title': '$chapterPrefix $i',
                'order': i,
                if (grouped && i <= 12) 'group': {'id': 'main', 'title': '正篇'},
                if (grouped && i > 12 && i <= 24)
                  'group': {'id': 'extra', 'title': '番外'},
              },
          ],
          'nextCursor': start + 10 <= 25 ? '${start + 10}' : null,
        };
      });
  @override
  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async {
    if (removed || chapterId == missingChapterId) {
      throw const SourceException('notFound', 'Removed');
    }
    opened.add(chapterId);
    return _Chapter('Chapter $chapterId');
  }
}

class _Chapter implements ReadingChapter {
  _Chapter(this.title);
  @override
  final String title;
  @override
  int get pageCount => 3;
  @override
  Future<Uint8List> readPage(int index) async => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );
}

void main() {
  late ExploreFixture fixture;
  late _Catalog catalog;
  late Favorites favorites;
  late History history;
  late ReadLater readLater;
  late ReaderSettingsModel settings;
  final summary = ComicSummary.fromJson('alpha', {
    'id': 'comic',
    'title': 'Summary title',
  });
  const identity = ComicIdentity('alpha', 'comic');

  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
    catalog = _Catalog(fixture.sources);
    favorites = Favorites(FavoritesRepository(fixture.database));
    history = History(HistoryRepository(fixture.database));
    readLater = ReadLater(ReadLaterRepository(fixture.database));
    settings = await createReaderSettings();
  });
  tearDown(() async {
    await fixture.close();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester tester, {
    Widget? home,
    ComicsService? comics,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          comicsProvider.overrideWithValue(comics ?? catalog),
          favoritesProvider.overrideWithValue(favorites),
          historyProvider.overrideWithValue(history),
          readLaterProvider.overrideWithValue(readLater),
          readerSettingsModelProvider.overrideWithValue(settings),
        ],
        child: MaterialApp(
          theme: ThemeData(
            colorSchemeSeed: Colors.blue,
            brightness: brightness,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home ?? ComicDetailPage(summary: summary),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  }

  for (final description in [
    null,
    '',
    ' \n ',
    'Short description',
    'One\nTwo\nThree\nFour',
  ]) {
    testWidgets(
      'Description without overflow has no expand button: $description',
      (tester) async {
        catalog.description = description;
        await mount(tester);
        expect(find.text('展开简介'), findsNothing);
        expect(find.text('收起简介'), findsNothing);
        expect(
          find.text('简介'),
          description?.trim().isNotEmpty == true
              ? findsOneWidget
              : findsNothing,
        );
        await finish(tester);
      },
    );
  }

  testWidgets(
    'Overflowing description expands and collapses using the chapter expansion style',
    (tester) async {
      const description = 'One\nTwo\nThree\nFour\nFive';
      catalog.description = description;
      await mount(tester);
      final expand = find.widgetWithText(TextButton, '展开简介');
      expect(expand, findsOneWidget);
      expect(tester.widget<Text>(find.text(description)).maxLines, 4);
      expect(
        find.descendant(of: expand, matching: find.byIcon(Icons.expand_more)),
        findsOneWidget,
      );
      expect(
        tester.getCenter(expand).dx,
        tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
      );
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await settle(tester);
      expect(tester.widget<Text>(find.text(description)).maxLines, isNull);
      final collapse = find.widgetWithText(TextButton, '收起简介');
      expect(
        find.descendant(of: collapse, matching: find.byIcon(Icons.expand_less)),
        findsOneWidget,
      );
      await tester.ensureVisible(collapse);
      await tester.tap(collapse);
      await settle(tester);
      expect(tester.widget<Text>(find.text(description)).maxLines, 4);
      await finish(tester);
    },
  );

  testWidgets('Description overflow follows available width and text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    catalog.description = '这是一段会根据页面宽度和字体大小自动换行的简介。' * 2;
    await mount(tester);
    expect(find.text('展开简介'), findsNothing);
    await mount(tester, textScale: 2);
    expect(find.text('展开简介'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('Long chapter names stay on one line with ellipsis', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    catalog.chapterPrefix = 'A very long chapter title that should never wrap';
    await mount(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('1')),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    final button = find.byKey(const ValueKey('1'));
    final label = tester.widget<Text>(
      find.descendant(of: button, matching: find.byType(Text)),
    );
    expect(label.maxLines, 1);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('Queue button toggles and entering reader removes the comic', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.text('稍后再看'));
    await settle(tester);
    expect(find.text('取消稍后再看'), findsOneWidget);
    expect(
      (await tester.runAsync(() => readLater.watch().first))!.single.title,
      'Full title',
    );
    await tester.tap(find.text('取消稍后再看'));
    await settle(tester);
    expect(await tester.runAsync(() => readLater.watch().first), isEmpty);
    await tester.tap(find.text('稍后再看'));
    await settle(tester);
    await tester.tap(find.text('开始阅读'));
    await settle(tester);
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(await tester.runAsync(() => readLater.watch().first), isEmpty);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('稍后再看'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Failed reader preparation keeps the comic queued', (
    tester,
  ) async {
    await tester.runAsync(() => readLater.add(summary));
    catalog.removed = true;
    await mount(tester);
    await tester.tap(find.text('开始阅读'));
    await settle(tester);
    expect(find.byType(ReaderPage), findsNothing);
    expect(
      (await tester.runAsync(() => readLater.watch().first))!.single.id,
      summary.id,
    );
    await finish(tester);
  });

  testWidgets('Queue list shows shared source badges and Local imports', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await readLater.add(summary);
      await readLater.add(
        const ComicSummary(
          sourceId: 'local',
          id: 'imported',
          title: 'Imported',
        ),
      );
      await readLater.add(
        const ComicSummary(
          sourceId: 'removed',
          id: 'comic',
          title: 'Unavailable source',
        ),
      );
    });
    await mount(
      tester,
      home: ProviderScope(
        overrides: [sourceCatalogProvider.overrideWithValue(fixture.sources)],
        child: const ReadLaterPage(),
      ),
    );
    final sourceName = fixture.sources.installed
        .firstWhere((s) => s.manifest.id == summary.sourceId)
        .manifest
        .name;
    expect(find.widgetWithText(ComicSourceBadge, sourceName), findsOneWidget);
    expect(find.widgetWithText(ComicSourceBadge, 'Local'), findsOneWidget);
    expect(find.widgetWithText(ComicSourceBadge, 'removed'), findsOneWidget);
    for (final (source, _) in [
      (sourceName, summary.title),
      ('Local', 'Imported'),
      ('removed', 'Unavailable source'),
    ]) {
      expect(
        tester.getRect(find.widgetWithText(ComicSourceBadge, source)).right,
        closeTo(
          tester.view.physicalSize.width / tester.view.devicePixelRatio - 24,
          0.01,
        ),
      );
    }
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets(
    'Queue list opens details without removing and supports manual removal',
    (tester) async {
      await tester.runAsync(() => readLater.add(summary));
      await mount(tester, home: const ReadLaterPage());
      expect(find.byTooltip('选择'), findsNothing);
      await tester.tap(find.text('Summary title'));
      await settle(tester);
      expect(find.byType(ComicDetailPage), findsOneWidget);
      expect(
        await tester.runAsync(() => readLater.watch().first),
        hasLength(1),
      );
      await tester.pageBack();
      await settle(tester);
      await tester.longPress(find.text('Summary title'));
      await settle(tester);
      expect(find.text('已选 1'), findsOneWidget);
      expect(find.byTooltip('全选'), findsOneWidget);
      await tester.tap(find.byTooltip('操作'));
      await settle(tester);
      await tester.tap(find.text('删除'));
      await settle(tester);
      await tester.tap(find.text('删除'));
      await settle(tester);
      expect(find.text('暂无稍后再看的作品'), findsOneWidget);
      expect(await tester.runAsync(() => readLater.watch().first), isEmpty);
      await finish(tester);
    },
  );

  testWidgets(
    'Displays metadata, folds chapters, expands with pagination and reverses the complete directory',
    (tester) async {
      await mount(tester);
      expect(find.text('Full title'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Full title')).style?.fontSize, 20);
      expect(
        tester.getTopLeft(find.text('创作者')).dy,
        tester.getTopLeft(find.text('Author')).dy,
      );
      expect(
        tester.getTopLeft(find.text('主题')).dy,
        tester.getTopLeft(find.text('Adventure')).dy,
      );
      expect(find.text('Author'), findsOneWidget);
      expect(find.text('Adventure'), findsOneWidget);
      expect(find.text('Description'), findsOneWidget);
      expect(find.text('连载中'), findsOneWidget);
      expect(catalog.pages, 1);
      final list = find.byType(ListView);
      await tester.scrollUntilVisible(
        find.text('显示全部 (10+)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('显示全部 (10+)'));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Chapter 25'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(catalog.pages, 3);
      await tester.scrollUntilVisible(
        find.text('收起章节'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('收起章节'));
      await settle(tester);
      await tester.drag(list, const Offset(0, 5000));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('正序'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('正序'));
      await settle(tester);
      expect(find.byTooltip('倒序'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Chapter 25'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Chapter 25'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testWidgets(
    'Chapter tabs filter by source group and retain per-group order and expansion',
    (tester) async {
      catalog.grouped = true;
      await mount(tester);
      expect(catalog.pages, 3);
      expect(find.text('创作者'), findsOneWidget);
      expect(find.text('主题'), findsOneWidget);
      expect(find.text('作者'), findsNothing);
      await tester.scrollUntilVisible(
        find.byTooltip('正序'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('正序'));
      await settle(tester);
      expect(find.text('Chapter 12'), findsOneWidget);
      expect(find.text('Chapter 25'), findsNothing);
      await tester.tap(find.text('番外'));
      await settle(tester);
      expect(find.byTooltip('正序'), findsOneWidget);
      expect(find.text('Chapter 13'), findsOneWidget);
      expect(find.text('Chapter 12'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('显示全部 (12)'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('显示全部 (12)'));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Chapter 24'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Chapter 24'), findsOneWidget);
      await tester.tap(find.byTooltip('回到顶部'));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('正序'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('默认'));
      await settle(tester);
      expect(find.text('Chapter 25'), findsOneWidget);
      expect(find.text('Chapter 13'), findsNothing);
      await tester.tap(find.text('正篇'));
      await settle(tester);
      expect(find.byTooltip('倒序'), findsOneWidget);
      expect(find.text('Chapter 12'), findsOneWidget);
      await tester.tap(find.text('番外'));
      await settle(tester);
      expect(find.byTooltip('正序'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('收起章节'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testWidgets(
    'Narrow dark layout wraps actions and supports large text without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, brightness: Brightness.dark, textScale: 1.5);
      await tester.tap(find.text('稍后再看'));
      await settle(tester);
      expect(
        tester.getTopLeft(find.text('取消稍后再看')).dy,
        greaterThan(tester.getTopLeft(find.text('收藏')).dy),
      );
      expect(find.text('评论'), findsNothing);
      expect(find.text('分享'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Chapter 1'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('默认'), findsNothing);
      final first = tester.getRect(find.byKey(const ValueKey('1')));
      final second = tester.getRect(find.byKey(const ValueKey('2')));
      expect(first.top, second.top);
      expect(first.right, lessThan(second.left));
      await tester.tap(find.byTooltip('回到顶部'));
      await settle(tester);
      expect(find.byTooltip('回到顶部'), findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testWidgets(
    'Detail and chapter failures retry independently without hiding summary or favorite action',
    (tester) async {
      catalog.failDetails = true;
      catalog.failChapters = true;
      await mount(tester);
      expect(find.text('Summary title'), findsOneWidget);
      expect(find.textContaining('detail offline'), findsOneWidget);
      expect(find.textContaining('chapter offline'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '收藏'))
            .onPressed,
        isNotNull,
      );
      catalog.failDetails = false;
      await tester.tap(find.text('重试').first);
      await settle(tester);
      expect(find.text('Full title'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('重试'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('chapter offline'), findsOneWidget);
      catalog.failChapters = false;
      await tester.tap(find.text('重试'));
      await settle(tester);
      expect(find.textContaining('chapter offline'), findsNothing);
      expect(catalog.pages, 1);
      await finish(tester);
    },
  );

  testWidgets(
    'Favorite action adds memberships and editing can remove the last membership',
    (tester) async {
      await tester.runAsync(() => favorites.createList('My list'));
      await mount(tester);
      await tester.tap(find.text('收藏'));
      await settle(tester);
      await tester.tap(find.text('My list'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加'));
      await settle(tester);
      expect(find.text('已收藏'), findsOneWidget);
      await tester.tap(find.text('已收藏'));
      await settle(tester);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
      await tester.tap(find.text('My list'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await settle(tester);
      expect(find.text('收藏'), findsOneWidget);
      expect(
        (await tester.runAsync(favorites.load))!.contains(identity),
        isFalse,
      );
      await finish(tester);
    },
  );

  testWidgets(
    'Continue restores chapter and page; explicit chapter resets position; next chapter is manual',
    (tester) async {
      await tester.runAsync(
        () => history.save(
          comic: identity,
          chapterId: '2',
          title: 'Chapter 2',
          pageCount: 3,
          position: const ReadingPosition(pageIndex: 1, pageOffset: 0.25),
        ),
      );
      await mount(tester);
      expect(find.text('继续阅读'), findsOneWidget);
      await tester.tap(find.text('继续阅读'));
      await settle(tester);
      var reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.chapter.title, 'Chapter 2');
      expect(reader.initialPosition.pageIndex, 1);
      expect(reader.initialPosition.pageOffset, 0.25);
      await tester.tap(find.byTooltip('下一章'));
      await settle(tester);
      reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.chapter.title, 'Chapter 3');
      expect(reader.initialPosition.pageIndex, 0);
      await tester.pageBack();
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Chapter 2'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Chapter 2'));
      await settle(tester);
      reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.initialPosition.pageIndex, 0);
      expect(catalog.opened, ['2', '3', '2']);
      await tester.pageBack();
      await settle(tester);
      await finish(tester);
    },
  );

  testWidgets(
    'The same detail page displays and reads an imported comic through ComicsService',
    (tester) async {
      late LocalComicsService local;
      late LocalComic imported;
      await tester.runAsync(() async {
        local = LocalComicsService(
          LocalComicsModel(LocalCatalogRepository(fixture.database)),
          Directory('${fixture.directory.path}/local'),
        );
        await local.initialize();
        final bytes = await _Chapter('Local').readPage(0);
        imported = await local.importArchive(
          'Local.cbz',
          Stream.value(comicZip({'1.png': bytes})),
        );
      });
      await mount(
        tester,
        comics: ComicsService(local: local),
        home: ComicDetailPage(summary: imported.summary),
      );
      expect(find.text('Local'), findsWidgets);
      expect(find.textContaining('加载失败'), findsNothing);
      await tester.tap(find.text('开始阅读'));
      await settle(tester);
      expect(
        tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
        'Local',
      );
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('继续阅读'), findsOneWidget);
      await finish(tester);
    },
  );

  testWidgets('Online favorites reopen the comic detail page', (tester) async {
    await tester.runAsync(() async {
      final list = await favorites.createList('My list');
      await favorites.add(
        [const FavoriteItem(identity, 'Saved title')],
        {list},
      );
    });
    await mount(tester, home: const FavoritesPage());
    await tester.tap(find.text('Saved title'));
    await settle(tester);
    expect(find.byType(ComicDetailPage), findsOneWidget);
    expect(find.text('Full title'), findsOneWidget);
    expect(find.text('已收藏'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await finish(tester);
  });

  testWidgets(
    'New reading starts from the earliest chapter even when directory is reversed',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('正序'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('正序'));
      await settle(tester);
      expect(catalog.pages, 3);
      await tester.drag(find.byType(ListView), const Offset(0, 5000));
      await settle(tester);
      await tester.tap(find.text('开始阅读'));
      await settle(tester);
      expect(
        tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
        'Chapter 1',
      );
      expect(tester.takeException(), isNull);
      await tester.pageBack();
      await settle(tester);
      await finish(tester);
    },
  );

  testWidgets(
    'A missing next chapter is not reported as invalid reading history',
    (tester) async {
      await tester.runAsync(
        () => history.save(
          comic: identity,
          chapterId: '2',
          title: 'Chapter 2',
          pageCount: 3,
          position: const ReadingPosition(pageIndex: 1),
        ),
      );
      catalog.missingChapterId = '3';
      await mount(tester);
      await tester.tap(find.text('继续阅读'));
      await settle(tester);
      await tester.tap(find.byTooltip('下一章'));
      await settle(tester);
      expect(
        tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
        'Chapter 2',
      );
      expect(find.textContaining('Removed'), findsOneWidget);
      expect(find.textContaining('历史章节已失效'), findsNothing);
      await tester.pageBack();
      await settle(tester);
      await finish(tester);
    },
  );

  testWidgets(
    'Removed historical chapter stays on details and asks for a new selection',
    (tester) async {
      await tester.runAsync(
        () => history.save(
          comic: identity,
          chapterId: 'removed',
          title: 'Old chapter',
          pageCount: 3,
          position: const ReadingPosition(pageIndex: 1),
        ),
      );
      catalog.removed = true;
      await tester.runAsync(() => readLater.add(summary));
      await mount(tester);
      await tester.tap(find.text('继续阅读'));
      await settle(tester);
      expect(find.byType(ReaderPage), findsNothing);
      expect(find.textContaining('历史章节已失效，请重新选择章节'), findsOneWidget);
      expect(catalog.opened, isEmpty);
      final previous = (await tester.runAsync(() => history.find(identity)))!;
      expect(previous.chapterId, 'removed');
      expect(previous.pageIndex, 1);
      expect(
        (await tester.runAsync(() => readLater.watch().first))!.single.id,
        summary.id,
      );
      await finish(tester);
    },
  );
}
