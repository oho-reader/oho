import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/app_database.dart';
import 'package:oho/local/pages/local_comics_page.dart';
import 'package:oho/local/storage/store.dart';
import 'package:oho/preferences/reader/preferences.dart';
import 'package:oho/reader/reader_page.dart';
import 'package:oho/reader/navigation/chapter_view.dart';

import '../../support/local_archive.dart';
import '../../support/reader_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late LocalComicStore store;
  late ReaderPreferences preferences;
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
    store = LocalComicStore(database, directory);
    await store.initialize();
    preferences = await createReaderPreferences();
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
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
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
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      LocalComicsPage(preferences: preferences, store: store),
                ),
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
      expect(find.text('Local'), findsNothing);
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
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.delete_outline),
            )
            .onPressed,
        isNull,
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
      await tester.tap(find.byTooltip('删除'));
      await tester.pumpAndSettle();
      expect(find.text('删除 3 本漫画？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('已选 3'), findsOneWidget);
      await tester.tap(find.byTooltip('删除'));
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

  testWidgets(
    'A normal tap opens the persisted chapter without saving progress',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('third'));
      await settle(tester);
      final cache = tester.widget<ChapterView>(find.byType(ChapterView)).cache;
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
