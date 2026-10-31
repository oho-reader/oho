import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/local.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/ui/local/local_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/viewport.dart';
import 'package:oho/ui/shared/comic_list.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';

import '../../support/local_archive.dart';
import '../../support/reader_settings.dart';
import '../../support/test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late LocalComicsService store;
  late ReaderSettingsModel settings;
  late List<int> png;

  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_local_page_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    await database.open();
    store = LocalComicsService(
      LocalComicsModel(LocalCatalogRepository(database)),
      directory,
    );
    await store.initialize();
    settings = await createReaderSettings();
    for (final title in ['first', 'second', 'third']) {
      await store.importArchive(
        '$title.cbz',
        Stream.value(comicZip({'1.png': png})),
      );
    }
  });
  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    // File reads and deletion cross the real IO loop between widget frames.
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (attempt > 10 &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.text('添加中…').evaluate().isEmpty &&
          !tester.binding.hasScheduledFrame) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      testApp(
        readerSettings: settings,
        localComics: store,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const LocalComicsPage()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  testWidgets(
    'Selection actions, system back, confirmation and batch deletion',
    (tester) async {
      await open(tester);
      expect(find.byTooltip('选择'), findsNothing);
      expect(find.text('Local'), findsNWidgets(3));
      expect(find.byType(ComicSourceBadge), findsNWidgets(3));
      for (var index = 0; index < 3; index++) {
        expect(
          tester.getRect(find.byType(ComicSourceBadge).at(index)).right,
          closeTo(
            tester.view.physicalSize.width / tester.view.devicePixelRatio - 24,
            0.01,
          ),
        );
      }
      expect(find.text('未读'), findsNothing);
      expect(find.text('0/1'), findsNothing);
      expect(
        tester.getTopLeft(find.text('third')).dy,
        tester.getTopLeft(find.byType(Image).first).dy,
      );
      // Assert rendered size: ListTile.leading would cap the image height.
      expect(tester.getSize(find.byType(Image).first), const Size(96, 128));
      await tester.longPress(find.text('third'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      await tester.tap(find.text('second'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2'), findsOneWidget);
      expect(find.byType(ReaderPage), findsNothing);
      await tester.tap(find.byTooltip('反选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      await tester.tap(find.byTooltip('全不选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 0'), findsOneWidget);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>),
            )
            .enabled,
        isFalse,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LocalComicsPage), findsOneWidget);
      expect(find.byTooltip('导入漫画'), findsOneWidget);
      await tester.longPress(find.text('third'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 3'), findsOneWidget);
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('删除 3 本漫画？'), findsOneWidget);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
        isNull,
      );
      expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
      expect(find.widgetWithText(TextButton, '删除'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('已选 3'), findsOneWidget);
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '删除'));
      await settle(tester);
      expect(find.text('暂无本地漫画'), findsOneWidget);
      expect(find.textContaining('点击'), findsNothing);
      expect(find.byTooltip('导入漫画'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('Local list shares progress badges and batch favorites', (
    tester,
  ) async {
    final favorites = Favorites(FavoritesRepository(database));
    final history = History(HistoryRepository(database));
    final liveStore = LocalComicsService(
      LocalComicsModel(LocalCatalogRepository(database), history: history),
      directory,
    );
    late LocalComic third;
    late int listId;
    await tester.runAsync(() async {
      third = (await liveStore.list()).first;
      listId = await favorites.createList('Reading');
      await favorites.add(
        [FavoriteItem(ComicIdentity.local(third.id), third.title)],
        {listId},
      );
      await history.save(
        comic: ComicIdentity.local(third.id),
        chapterId: 'main',
        title: third.title,
        pageCount: 1,
        position: const ReadingPosition(pageIndex: 0),
      );
    });
    await tester.pumpWidget(
      testApp(
        readerSettings: settings,
        localComics: liveStore,
        favorites: favorites,
        home: const LocalComicsPage(),
      ),
    );
    await settle(tester);
    expect(find.text('1/1'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.textContaining('第1章'), findsNothing);
    await tester.longPress(find.text('second'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到收藏'));
    await settle(tester);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Reading'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await settle(tester);
    expect(
      (await tester.runAsync(favorites.load))!.inList(listId),
      hasLength(2),
    );
    expect(find.text('已选 1'), findsNothing);
    expect(
      tester
          .widget<ComicListPage>(find.byType(ComicListPage))
          .entries
          .where((entry) => entry.isFavorite),
      hasLength(2),
    );
    expect(find.byIcon(Icons.bookmark), findsNWidgets(2));
    expect(
      await tester.runAsync(
        () => File('${directory.path}/${third.id}/0.page').exists(),
      ),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets(
    'A normal tap opens the persisted chapter without saving progress',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('third'));
      await settle(tester);
      final cache = tester
          .widget<ReaderViewport>(find.byType(ReaderViewport))
          .cache;
      for (var attempt = 0; attempt < 100 && cache.completed == 0; attempt++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(cache.completed, 1);
      expect(cache[0].error, isNull);
      final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.chapter.title, 'third');
      expect(reader.chapter.pageCount, 1);
      expect(reader.preloadAll, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );
}
