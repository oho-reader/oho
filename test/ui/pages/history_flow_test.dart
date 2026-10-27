import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/content/comic_identity.dart';
import 'package:oho/content/reading_position.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/local.dart';
import 'package:oho/io/files/comics.dart';
import 'package:oho/library/history.dart';
import 'package:oho/local/catalog.dart';
import 'package:oho/preferences/reader.dart';
import 'package:oho/preferences/reader_settings.dart';
import 'package:oho/ui/pages/reader/viewport.dart';
import 'package:oho/app/navigation.dart';
import 'package:oho/ui/pages/reader/reader.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../support/local_archive.dart';
import '../../support/reader_preferences.dart';

class _DelayedHistory extends History {
  _DelayedHistory(super.repository);

  final started = <ReadingPosition>[];
  final writes = <Completer<void>>[];

  @override
  Future<void> save({
    required ComicIdentity comic,
    required String chapterId,
    required String title,
    required int pageCount,
    required ReadingPosition position,
  }) async {
    started.add(position);
    final write = Completer<void>();
    writes.add(write);
    await write.future;
    await super.save(
      comic: comic,
      chapterId: chapterId,
      title: title,
      pageCount: pageCount,
      position: position,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late History history;
  late LocalCatalog store;
  late LocalComic comic;
  late ReaderPreferences preferences;
  late List<int> png;
  late List<int> squarePng;

  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(20, 160);
    png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    final square = await picture.toImage(20, 20);
    squarePng = (await square.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    square.dispose();
    picture.dispose();
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_history_flow_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    history = History(HistoryRepository(database));
    store = LocalCatalog(
      LocalCatalogRepository(database),
      ComicStorage(directory),
      history: history,
    );
    await store.initialize();
    comic = await store.importArchive(
      'comic.cbz',
      Stream.value(
        comicZip({for (var index = 0; index < 4; index++) '$index.png': png}),
      ),
    );
    preferences = await createReaderPreferences();
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          !tester.binding.hasScheduledFrame &&
          attempt > 20) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<HistoryEntry?> record(WidgetTester tester) =>
      tester.runAsync<HistoryEntry?>(
        () => history.find(ComicIdentity.local(comic.id)),
      );

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      OhoApp(preferences: preferences, localComics: store, history: history),
    );
    await tester.ensureVisible(find.text('本地漫画'));
    await tester.tap(find.text('本地漫画'));
    await settle(tester);
  }

  testWidgets(
    'All list entry points resume; deleting history resets progress without deleting files',
    (tester) async {
      await start(tester);
      expect(await record(tester), isNull);
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect((await record(tester))!.pageIndex, 0);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
      await tester.pump();
      // Exit before the debounce expires: disposal must flush the latest position.
      await tester.pageBack();
      await settle(tester);
      expect((await record(tester))!.pageIndex, 2);
      expect(find.text('Local'), findsNothing);
      expect(find.text('3/4'), findsOneWidget);
      expect(find.text('第 3 页'), findsNothing);
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.text('3 / 4'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.text('历史'));
      await settle(tester);
      expect(find.text('第1章-第3页'), findsOneWidget);
      expect(find.text('3/4'), findsOneWidget);
      expect(find.text('Local'), findsOneWidget);
      final cover = tester.getRect(find.byType(Image));
      expect(tester.getTopLeft(find.text('comic')).dy, cover.top);
      expect(tester.getTopLeft(find.text('3/4')).dx, cover.left + 6);
      expect(tester.getTopLeft(find.text('3/4')).dy, cover.top + 3);
      expect(tester.getBottomRight(find.text('第1章-第3页')).dy, cover.bottom);
      expect(
        tester.getTopRight(find.text('Local')).dx,
        lessThan(tester.getTopLeft(find.text('第1章-第3页')).dx),
      );
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.text('3 / 4'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(3);
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      expect(find.textContaining('已读完'), findsOneWidget);
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.text('4 / 4'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tester.longPress(find.text('comic'));
      await tester.pumpAndSettle();
      for (final action in ['全选', '全不选', '反选', '操作']) {
        expect(find.byTooltip(action), findsOneWidget);
      }
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.textContaining('同时清除所选漫画的阅读进度'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '删除'));
      await settle(tester);
      expect(find.text('暂无阅读历史'), findsOneWidget);
      expect(await record(tester), isNull);
      expect(
        await tester.runAsync(
          () => File('${directory.path}/${comic.id}/0.page').exists(),
        ),
        isTrue,
      );
      await tester.pageBack();
      await settle(tester);
      await tester.ensureVisible(find.text('本地漫画'));
      await tester.tap(find.text('本地漫画'));
      await settle(tester);
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.text('1 / 4'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tester.longPress(find.text('comic'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '删除'));
      await settle(tester);
      expect(find.text('暂无本地漫画'), findsOneWidget);
      expect(await record(tester), isNull);
      expect(
        await tester.runAsync(
          () => File('${directory.path}/${comic.id}/0.page').exists(),
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('Continuous long-image position survives closing and reopening', (
    tester,
  ) async {
    preferences = await createReaderPreferences(
      settings: const ReaderSettings(mode: ReadingMode.continuous),
    );
    await start(tester);
    await tester.tap(find.text('comic'));
    await settle(tester);
    await tester.drag(
      find.byType(ScrollablePositionedList),
      const Offset(0, -900),
    );
    await settle(tester);
    final before = (await record(tester))!;
    expect(before.pageIndex, 0);
    expect(before.pageOffset, greaterThan(0.2));
    await tester.pageBack();
    await settle(tester);
    await tester.tap(find.text('comic'));
    await settle(tester);
    final after = (await record(tester))!;
    expect(after.pageIndex, before.pageIndex);
    expect(after.pageOffset, closeTo(before.pageOffset, 0.01));
    final view = tester.widget<ReaderViewport>(find.byType(ReaderViewport));
    expect(view.pageOffset, closeTo(before.pageOffset, 0.01));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets(
    'Continuous completion includes a short last page below the current page',
    (tester) async {
      comic = (await tester.runAsync(
        () => store.importArchive(
          'short.cbz',
          Stream.value(
            comicZip({
              for (var index = 0; index < 4; index++) '$index.png': squarePng,
            }),
          ),
        ),
      ))!;
      preferences = await createReaderPreferences(
        settings: const ReaderSettings(mode: ReadingMode.continuous),
      );
      await start(tester);
      await tester.tap(find.text('short'));
      await settle(tester);
      await tester.drag(
        find.byType(ScrollablePositionedList),
        const Offset(0, -1200),
      );
      await settle(tester);
      final before = (await record(tester))!;
      expect(before.pageIndex, lessThan(3));
      expect(before.completed, isTrue);
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.text('short'));
      await settle(tester);
      final after = (await record(tester))!;
      expect(after.pageIndex, before.pageIndex);
      expect(after.pageOffset, closeTo(before.pageOffset, 0.01));
      expect(after.completed, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'Failed visible image does not create history from preloaded neighbors',
    (tester) async {
      await tester.runAsync(
        () => File('${directory.path}/${comic.id}/0.page').delete(),
      );
      await start(tester);
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.text('第 1 页加载失败'), findsOneWidget);
      expect(await record(tester), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('Closing navigation waits for disposal and all slow writes', (
    tester,
  ) async {
    final delayed = _DelayedHistory(HistoryRepository(database));
    Future<void>? opened;
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              opened =
                  ReadingNavigation(
                    preferences: preferences,
                    history: delayed,
                  ).open(
                    context,
                    comic: ComicIdentity.local(comic.id),
                    firstChapterId: 'main',
                    loadChapter: (_) => store.chapter(comic),
                  );
              opened!.then((_) => finished = true);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(delayed.started.map((position) => position.pageIndex), [0]);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(ReaderPage), findsNothing);
    expect(finished, isFalse);
    expect(delayed.started, hasLength(1));

    delayed.writes.first.complete();
    await settle(tester);
    expect(delayed.started.map((position) => position.pageIndex), [0, 2]);
    expect(finished, isFalse);
    delayed.writes.last.complete();
    await settle(tester);
    expect(finished, isTrue);
    await opened;
    expect((await record(tester))!.pageIndex, 2);
    expect(delayed.started, hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets(
    'Explicit chapter selection overrides the saved chapter and position',
    (tester) async {
      await tester.runAsync(
        () => history.save(
          comic: ComicIdentity.local(comic.id),
          chapterId: 'old',
          title: 'comic',
          pageCount: 4,
          position: const ReadingPosition(pageIndex: 2),
        ),
      );
      String? loaded;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  ReadingNavigation(
                    preferences: preferences,
                    history: history,
                  ).open(
                    context,
                    comic: ComicIdentity.local(comic.id),
                    firstChapterId: 'first',
                    explicitChapterId: 'chosen',
                    loadChapter: (id) {
                      loaded = id;
                      return store.chapter(comic);
                    },
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(loaded, 'chosen');
      expect(find.text('1 / 4'), findsOneWidget);
      expect((await record(tester))!.chapterId, 'chosen');
      expect((await record(tester))!.pageIndex, 0);
      expect(find.byType(ReaderPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );
}
