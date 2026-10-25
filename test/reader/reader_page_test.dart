import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/content/reading_chapter.dart';
import 'package:oho/reader/reader_page.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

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
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: ReaderPage(
        chapter: chapter,
        preloadAll: preloadAll,
        preloadPages: preloadPages,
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
    await tester.tap(find.text('从右到左'));
    await tester.pumpAndSettle();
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
      await tester.tap(find.text('连续滚动'));
      await tester.pumpAndSettle();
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
      await tester.tap(find.text('从左到右'));
      await tester.pumpAndSettle();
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
        await tester.tap(find.text(mode));
        await tester.pumpAndSettle();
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
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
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
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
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
      expect(find.byTooltip('预加载页数'), findsNothing);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      for (final mode in ['连续滚动', '从右到左', '从左到右']) {
        await tester.tap(find.text(mode));
        await tester.pumpAndSettle();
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

  testWidgets('prefetch count can be changed from the toolbar', (tester) async {
    final chapter = FakeChapter(pageCount: 8);
    await open(tester, chapter, preloadPages: 0);
    await tester.pumpAndSettle();
    expect(chapter.attempts.keys.toSet(), {0});
    await tester.tap(find.byTooltip('预加载页数'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预加载 3 页'));
    await tester.pumpAndSettle();
    expect(chapter.attempts.keys.toSet(), {0, 1, 2, 3});
    expect(chapter.attempts.values, everyElement(1));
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
    await tester.tap(find.text('连续滚动'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
