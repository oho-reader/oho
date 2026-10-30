import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/services/reader/reader.dart';
import 'package:oho/ui/reader/reader_settings_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/viewport.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../support/reader_settings.dart';
import '../../support/test_app.dart';

late Uint8List _png;

class FakeChapter implements ReadingChapter {
  FakeChapter({this.pageCount = 4, this.load});

  @override
  final int pageCount;
  final Future<Uint8List> Function(int index, int attempt)? load;
  final attempts = <int, int>{};

  @override
  String get title => '测试章节';

  @override
  Future<Uint8List> readPage(int index) {
    final attempt = attempts.update(
      index,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    return load?.call(index, attempt) ?? Future.value(_png);
  }
}

Future<void> open(
  WidgetTester tester,
  FakeChapter chapter, {
  bool preloadAll = false,
  int preloadPages = 3,
  ReaderSettingsModel? settingsModel,
  ReadingProgress? progress,
}) async {
  settingsModel ??= await createReaderSettings(
    settings: ReaderSettings(preloadPages: preloadPages),
  );
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      readerSettings: settingsModel,
      home: ReaderPage(
        chapter: chapter,
        preloadAll: preloadAll,
        progress: progress,
      ),
    ),
  );
  // Image decoding runs outside the test clock. Wait for the fixture to be
  // decoded before making assertions about continuous-page geometry.
  await tester.runAsync(
    () => precacheImage(
      MemoryImage(_png),
      tester.element(find.byType(ReaderPage)),
    ),
  );
  await tester.pump();
}

Future<void> tapReader(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  // A single tap waits for the double-tap recognizer to time out.
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('阅读器设置'));
  await tester.pumpAndSettle();
  expect(find.byType(ReaderSettingsPage), findsOneWidget);
}

Future<void> setMode(WidgetTester tester, String mode) async {
  await openSettings(tester);
  await tester.tap(find.byType(DropdownButton<ReadingMode>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(mode).last);
  await tester.pumpAndSettle();
  await tester.pageBack();
  await tester.pumpAndSettle();
}

Future<void> setPreloadPages(WidgetTester tester, int count) async {
  await openSettings(tester);
  tester.widget<Slider>(find.byType(Slider)).onChanged!(count.toDouble());
  await tester.pumpAndSettle();
  await tester.pageBack();
  await tester.pumpAndSettle();
}

Future<void> doubleTapReader(WidgetTester tester) async {
  await tester.tapAt(const Offset(180, 300));
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(const Offset(180, 300));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    _png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
  });

  testWidgets('backgrounding flushes progress before debounce expires', (
    tester,
  ) async {
    final saved = <ReadingPosition>[];
    final progress = ReadingProgress(
      save: (position) async => saved.add(position),
    );
    await open(tester, FakeChapter(), progress: progress);
    await tester.pumpAndSettle();
    expect(saved.last.pageIndex, 0);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(saved.last.pageIndex, 0);

    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(saved.last.pageIndex, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(saved.map((position) => position.pageIndex), [0, 2]);
  });

  testWidgets('replacing the chapter flushes to the old progress destination', (
    tester,
  ) async {
    final oldSaved = <ReadingPosition>[];
    final newSaved = <ReadingPosition>[];
    final oldStarted = <int>[];
    final oldWrite = Completer<void>();
    final oldProgress = ReadingProgress(
      save: (position) async {
        oldStarted.add(position.pageIndex);
        if (position.pageIndex == 1) await oldWrite.future;
        oldSaved.add(position);
      },
    );
    final newProgress = ReadingProgress(
      save: (position) async => newSaved.add(position),
    );
    await open(tester, FakeChapter(), progress: oldProgress);
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(1);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(oldSaved.map((position) => position.pageIndex), [0]);

    await open(tester, FakeChapter(), progress: newProgress);
    await tester.pumpAndSettle();
    expect(oldStarted, [0, 1]);
    expect(oldSaved.map((position) => position.pageIndex), [0]);
    expect(newSaved.map((position) => position.pageIndex), [0]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    // The old write still belongs to the old chapter after replacement/unmount.
    oldWrite.complete();
    await oldProgress.flush();
    expect(oldSaved.map((position) => position.pageIndex), [0, 1]);
    expect(newSaved, hasLength(1));
  });

  testWidgets('LTR and RTL clicks and swipes follow logical reading order', (
    tester,
  ) async {
    await open(tester, FakeChapter());
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    await tapReader(tester, const Offset(330, 300));
    expect(find.text('2 / 4'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(find.text('3 / 4'), findsOneWidget);
    await setMode(tester, '从右到左');
    expect(find.text('3 / 4'), findsOneWidget);
    await tapReader(tester, const Offset(30, 300));
    expect(find.text('4 / 4'), findsOneWidget);
    await tapReader(tester, const Offset(330, 300));
    expect(find.text('3 / 4'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.text('4 / 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'continuous scroll, seeking and mode changes retain the current page only in-session',
    (tester) async {
      await open(tester, FakeChapter());
      await tester.pumpAndSettle();
      await tapReader(tester, const Offset(330, 300));
      await setMode(tester, '连续滚动');
      expect(find.text('2 / 4'), findsOneWidget);
      expect(find.byType(ScrollablePositionedList), findsOneWidget);
      await tester.drag(
        find.byType(ScrollablePositionedList),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 / 4'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(0);
      await tester.pumpAndSettle();
      expect(find.text('1 / 4'), findsOneWidget);
      await setMode(tester, '从左到右');
      expect(find.text('1 / 4'), findsOneWidget);
      await tapReader(tester, const Offset(180, 300));
      expect(find.text('测试章节'), findsNothing);
      await tapReader(tester, const Offset(180, 300));
      expect(find.text('测试章节'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'double-tap zoom disables page turning until reset in every mode',
    (tester) async {
      await open(tester, FakeChapter());
      await tester.pumpAndSettle();
      for (final mode in ['从左到右', '从右到左', '连续滚动']) {
        await setMode(tester, mode);
        await doubleTapReader(tester);
        final viewer = tester.widget<InteractiveViewer>(
          find.byType(InteractiveViewer),
        );
        expect(
          viewer.transformationController!.value.getMaxScaleOnAxis(),
          closeTo(2.5, 0.01),
        );
        if (mode != '连续滚动') {
          await tapReader(tester, const Offset(330, 300));
          expect(find.text('1 / 4'), findsOneWidget);
          expect(
            tester.widget<PageView>(find.byType(PageView)).physics,
            isA<NeverScrollableScrollPhysics>(),
          );
        }
        await doubleTapReader(tester);
        expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 1);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('two-finger pinch works in all three modes', (tester) async {
    await open(tester, FakeChapter());
    await tester.pumpAndSettle();
    for (final mode in ['从左到右', '从右到左', '连续滚动']) {
      await setMode(tester, mode);
      final first = await tester.startGesture(
        const Offset(150, 260),
        pointer: 1,
      );
      final second = await tester.startGesture(
        const Offset(210, 320),
        pointer: 2,
      );
      await tester.pump();
      await first.moveTo(const Offset(100, 210));
      await second.moveTo(const Offset(260, 370));
      await tester.pump();
      await first.moveTo(const Offset(70, 180));
      await second.moveTo(const Offset(290, 400));
      await tester.pump();
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      expect(
        viewer.transformationController!.value.getMaxScaleOnAxis(),
        greaterThan(1.1),
        reason: mode,
      );
      await doubleTapReader(tester);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('delayed source errors can retry and do not block other pages', (
    tester,
  ) async {
    final delayed = Completer<Uint8List>();
    final chapter = FakeChapter(
      load: (index, attempt) {
        if (index == 0 && attempt == 1) return delayed.future;
        return Future.value(_png);
      },
    );
    await open(tester, chapter);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    delayed.completeError(StateError('模拟网络失败'));
    await tester.pumpAndSettle();
    expect(find.text('第 1 页加载失败'), findsOneWidget);
    await tapReader(tester, const Offset(330, 300));
    expect(find.text('2 / 4'), findsOneWidget);
    await tapReader(tester, const Offset(30, 300));
    expect(chapter.attempts[0], 1);
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(chapter.attempts[0], 2);
    expect(find.text('第 1 页加载失败'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid image bytes show a retryable error', (tester) async {
    await open(
      tester,
      FakeChapter(
        load: (index, attempt) async {
          return index == 0 && attempt == 1
              ? Uint8List.fromList([1, 2, 3])
              : _png;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('第 1 页加载失败'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('第 1 页加载失败'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loaded pages are never read again within a reading session', (
    tester,
  ) async {
    final chapter = FakeChapter();
    await open(tester, chapter);
    await tester.pumpAndSettle();
    for (var index = 0; index < chapter.pageCount; index++) {
      tester.widget<Slider>(find.byType(Slider)).onChanged!(index.toDouble());
      await tester.pumpAndSettle();
    }
    for (final mode in ['连续滚动', '从右到左', '从左到右']) {
      await setMode(tester, mode);
      for (final index in [0, 3, 1, 2, 0]) {
        tester.widget<Slider>(find.byType(Slider)).onChanged!(index.toDouble());
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
    }
    expect(chapter.attempts, {
      0: 1,
      1: 1,
      2: 1,
      3: 1,
    }, reason: 'Page navigation and mode switches must reuse loaded content.');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'eager reading waits for the entire chapter and then never loads while navigating',
    (tester) async {
      final last = Completer<Uint8List>();
      final chapter = FakeChapter(
        pageCount: 8,
        load: (index, attempt) {
          return index == 7 ? last.future : Future.value(_png);
        },
      );
      await open(tester, chapter, preloadAll: true);
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsNothing);
      expect(find.text('整章图片准备完成后开始阅读'), findsOneWidget);
      last.complete(_png);
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsOneWidget);
      expect(chapter.attempts.length, 8);
      expect(find.byType(SegmentedButton<ReadingMode>), findsNothing);
      await setPreloadPages(tester, 1);
      expect(chapter.attempts.length, 8);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      for (final mode in ['连续滚动', '从右到左', '从左到右']) {
        await setMode(tester, mode);
        for (final index in [7, 0, 5, 2]) {
          tester.widget<Slider>(find.byType(Slider)).onChanged!(
            index.toDouble(),
          );
          await tester.pump();
          expect(find.byType(CircularProgressIndicator), findsNothing);
          await tester.pumpAndSettle();
        }
      }
      expect(chapter.attempts.values, everyElement(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Changing eager mode retains the cache and applies current prefetch settings',
    (tester) async {
      final settingsModel = await createReaderSettings(
        settings: const ReaderSettings(preloadPages: 0),
      );
      final last = Completer<Uint8List>();
      final chapter = FakeChapter(
        load: (index, attempt) => index == 3 ? last.future : Future.value(_png),
      );
      await open(tester, chapter, settingsModel: settingsModel);
      await tester.pumpAndSettle();
      final cache = tester
          .widget<ReaderViewport>(find.byType(ReaderViewport))
          .cache;
      expect(chapter.attempts.keys.toSet(), {0});

      await open(
        tester,
        chapter,
        settingsModel: settingsModel,
        preloadAll: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('整章图片准备完成后开始阅读'), findsOneWidget);
      expect(find.byType(ReaderViewport), findsNothing);
      await settingsModel.setPreloadPages(2);
      await tester.pump();

      await open(tester, chapter, settingsModel: settingsModel);
      await tester.pumpAndSettle();
      expect(
        tester.widget<ReaderViewport>(find.byType(ReaderViewport)).cache,
        same(cache),
      );
      expect(cache.ahead, 2);
      last.complete(_png);
      await tester.pumpAndSettle();
      expect(chapter.attempts.values, everyElement(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Replacing a preparing chapter ignores its late image completion',
    (tester) async {
      final settingsModel = await createReaderSettings();
      final pending = Completer<Uint8List>();
      final oldChapter = FakeChapter(
        pageCount: 1,
        load: (_, _) => pending.future,
      );
      await open(
        tester,
        oldChapter,
        settingsModel: settingsModel,
        preloadAll: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('整章图片准备完成后开始阅读'), findsOneWidget);

      await open(
        tester,
        FakeChapter(pageCount: 1),
        settingsModel: settingsModel,
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);
      pending.complete(_png);
      await tester.pumpAndSettle();
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('整章图片准备完成后开始阅读'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Toolbar opens shared settings to change prefetch count', (
    tester,
  ) async {
    final chapter = FakeChapter(pageCount: 8);
    await open(tester, chapter, preloadPages: 0);
    await tester.pumpAndSettle();
    expect(chapter.attempts.keys.toSet(), {0});
    expect(find.byType(PopupMenuButton<int>), findsNothing);
    await setPreloadPages(tester, 3);
    expect(chapter.attempts.keys.toSet(), {0, 1, 2, 3});
    expect(chapter.attempts.values, everyElement(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reader and global settings share choices across chapters', (
    tester,
  ) async {
    final settingsModel = await createReaderSettings(
      settings: const ReaderSettings(
        mode: ReadingMode.rightToLeft,
        preloadPages: 0,
      ),
    );
    await open(tester, FakeChapter(), settingsModel: settingsModel);
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).reverse, isTrue);
    await setMode(tester, '连续滚动');
    await setPreloadPages(tester, 5);
    await openSettings(tester);
    expect(
      ProviderScope.containerOf(tester.element(find.byType(ReaderSettingsPage)))
          .read(readerSettingsModelProvider),
      same(settingsModel),
    );
    expect(find.text('连续滚动'), findsOneWidget);
    expect(find.text('5 页'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<ReadingMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从右到左').last);
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(1);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).reverse, isTrue);
    expect(settingsModel.settings.preloadPages, 1);
    tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
    await tester.pumpAndSettle();
    await open(tester, FakeChapter(), settingsModel: settingsModel);
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    expect(tester.widget<PageView>(find.byType(PageView)).reverse, isTrue);
    expect(settingsModel.settings.mode, ReadingMode.rightToLeft);
    expect(settingsModel.settings.preloadPages, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('single-page chapter and narrow layout remain usable', (
    tester,
  ) async {
    await open(tester, FakeChapter(pageCount: 1));
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
    await tapReader(tester, const Offset(300, 300));
    expect(find.text('1 / 1'), findsOneWidget);
    await setMode(tester, '连续滚动');
    expect(tester.takeException(), isNull);
  });
}
