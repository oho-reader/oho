import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/chapter_image_cache.dart';
import 'package:oho/ui/reader/reader_viewport.dart';

class _Chapter implements ChapterContent {
  _Chapter({this.loaded = false});
  final bool loaded;
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 5;
  @override
  Future<Uint8List> readPage(int index) async {
    if (!loaded) throw StateError('Unavailable');
    return Uint8List(0);
  }
}

void main() {
  Future<void> mount(
    WidgetTester tester, {
    ReadingMode mode = ReadingMode.leftToRight,
    bool tapToTurn = true,
    bool doubleTapZoom = true,
    bool longPressZoom = false,
    ValueChanged<int>? onPage,
    VoidCallback? onToggle,
    VoidCallback? onChapter,
    bool loaded = false,
    ValueChanged<ReadingPosition>? onPosition,
  }) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const Color(0xFF000000), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(800, 420);
    picture.dispose();
    addTearDown(image.dispose);
    final cache = ChapterImageCache(
      _Chapter(loaded: loaded),
      decode: (_) async => image.clone(),
    );
    addTearDown(cache.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderViewport(
          cache: cache,
          mode: mode,
          pageIndex: 0,
          tapToTurn: tapToTurn,
          doubleTapZoom: doubleTapZoom,
          longPressZoom: longPressZoom,
          onPageChanged: onPage ?? (_) {},
          onPositionChanged: onPosition,
          onToggleControls: onToggle ?? () {},
          hasNextChapter: true,
          onNextChapter: onChapter,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Offset point) async {
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }

  ScrollPosition position(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  for (final mode in ReadingMode.values) {
    testWidgets('$mode disabled tap navigation toggles everywhere', (
      tester,
    ) async {
      var toggles = 0;
      final pages = <int>[];
      await mount(
        tester,
        mode: mode,
        tapToTurn: false,
        onToggle: () => toggles++,
        onPage: pages.add,
      );
      for (final point in [
        const Offset(50, 100),
        const Offset(400, 300),
        const Offset(750, 500),
      ]) {
        await tap(tester, point);
      }
      expect(toggles, 3);
      expect(pages, isEmpty);
      expect(position(tester).pixels, 0);
    });
  }

  for (final mode in [ReadingMode.leftToRight, ReadingMode.rightToLeft]) {
    testWidgets('$mode uses reading order and stays at chapter boundaries', (
      tester,
    ) async {
      var toggles = 0;
      var chapters = 0;
      final pages = <int>[];
      await mount(
        tester,
        mode: mode,
        onPage: pages.add,
        onToggle: () => toggles++,
        onChapter: () => chapters++,
      );
      final next = Offset(mode == ReadingMode.leftToRight ? 750 : 50, 300);
      final previous = Offset(mode == ReadingMode.leftToRight ? 50 : 750, 300);
      await tap(tester, previous);
      expect(pages, isEmpty);
      await tap(tester, next);
      expect(pages, [1]);
      await tap(tester, const Offset(400, 300));
      expect(toggles, 1);
      for (var i = 0; i < 6; i++) {
        await tap(tester, next);
      }
      expect(pages.last, 4);
      expect(chapters, 0);
    });
  }

  testWidgets('continuous taps move one viewport and clamp both boundaries', (
    tester,
  ) async {
    var toggles = 0;
    var chapters = 0;
    await mount(
      tester,
      mode: ReadingMode.continuous,
      onToggle: () => toggles++,
      onChapter: () => chapters++,
    );
    final height = tester.getSize(find.byType(ReaderViewport)).height;
    await tap(tester, const Offset(100, 100));
    expect(position(tester).pixels, 0);
    await tap(tester, const Offset(100, 500));
    expect(position(tester).pixels, closeTo(height, 0.1));
    await tap(tester, const Offset(100, 300));
    expect(toggles, 1);
    await tap(tester, const Offset(100, 100));
    expect(position(tester).pixels, closeTo(0, 0.1));
    for (var i = 0; i < 5; i++) {
      await tap(tester, const Offset(100, 500));
    }
    expect(position(tester).pixels, position(tester).maxScrollExtent);
    expect(chapters, 0);
  });

  testWidgets(
    'disabled double tap never flips pages even in a navigation zone',
    (tester) async {
      var toggles = 0;
      final pages = <int>[];
      await mount(
        tester,
        doubleTapZoom: false,
        onToggle: () => toggles++,
        onPage: pages.add,
      );
      await tester.tapAt(const Offset(750, 300));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(750, 300));
      await tester.pumpAndSettle();
      expect(toggles, 2);
      expect(pages, isEmpty);
    },
  );

  testWidgets('zoomed taps only toggle controls', (tester) async {
    var toggles = 0;
    final pages = <int>[];
    await mount(tester, onToggle: () => toggles++, onPage: pages.add);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tap(tester, const Offset(750, 300));
    expect(pages, isEmpty);
    expect(toggles, 1);
  });

  testWidgets(
    'continuous temporary pan crosses images and restores its starting position',
    (tester) async {
      var chapters = 0;
      final progress = <ReadingPosition>[];
      await mount(
        tester,
        mode: ReadingMode.continuous,
        longPressZoom: true,
        loaded: true,
        onPosition: progress.add,
        onChapter: () => chapters++,
      );
      await tap(tester, const Offset(100, 500));
      final initialPixels = position(tester).pixels;
      progress.clear();
      final gesture = await tester.startGesture(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, -1000));
      await tester.pumpAndSettle();
      expect(position(tester).pixels, greaterThan(initialPixels));
      expect(progress, isEmpty);
      await gesture.moveBy(const Offset(0, -10000));
      await tester.pumpAndSettle();
      expect(position(tester).pixels, position(tester).maxScrollExtent);
      await gesture.moveBy(const Offset(0, 20000));
      await tester.pumpAndSettle();
      expect(position(tester).pixels, position(tester).minScrollExtent);
      expect(progress, isEmpty);
      final zoom = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      expect(zoom.transformationController!.value.getMaxScaleOnAxis(), 2.5);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(position(tester).pixels, closeTo(initialPixels, 0.1));
      expect(zoom.transformationController!.value, Matrix4.identity());
      expect(chapters, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('temporary paged zoom cannot flip pages or pull a chapter', (
    tester,
  ) async {
    final pages = <int>[];
    var chapters = 0;
    var toggles = 0;
    await mount(
      tester,
      longPressZoom: true,
      loaded: true,
      onPage: pages.add,
      onChapter: () => chapters++,
      onToggle: () => toggles++,
    );
    final gesture = await tester.startGesture(const Offset(100, 300));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(-2000, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(4000, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(pages, isEmpty);
    expect(chapters, 0);
    expect(toggles, 0);
    expect(position(tester).pixels, 0);
  });

  testWidgets('unloaded pages still report updated page index on navigation', (
    tester,
  ) async {
    final positions = <ReadingPosition>[];
    await mount(
      tester,
      mode: ReadingMode.leftToRight,
      loaded: false,
      onPosition: positions.add,
    );
    await tap(tester, const Offset(750, 300));
    expect(positions, isNotEmpty);
    expect(positions.last.pageIndex, 1);
    expect(positions.last.completed, isFalse);
  });
}
