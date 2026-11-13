import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/reader_chapter_edges.dart';
import 'package:oho/ui/app_theme.dart';

const _pageKey = ValueKey('page');

Future<void> _mountPullReader(
  WidgetTester tester, {
  ReadingMode mode = ReadingMode.continuous,
  bool hasPrevious = true,
  bool hasNext = true,
  bool locked = false,
  bool switching = false,
  VoidCallback? onPrevious,
  VoidCallback? onNext,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      scrollBehavior: const AppScrollBehavior(),
      home: ReaderChapterEdges(
        mode: mode,
        atStart: true,
        atEnd: true,
        locked: locked,
        controlsVisible: true,
        switching: switching,
        hasPrevious: hasPrevious,
        hasNext: hasNext,
        previousTitle: 'Previous chapter title',
        nextTitle: 'Next chapter title',
        onPrevious: onPrevious ?? () {},
        onNext: onNext ?? () {},
        child: LayoutBuilder(
          builder: (_, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            scrollDirection: mode == ReadingMode.continuous
                ? Axis.vertical
                : Axis.horizontal,
            reverse: mode == ReadingMode.rightToLeft,
            child: SizedBox(
              key: _pageKey,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              child: const ColoredBox(color: Colors.blue),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final mode in ReadingMode.values) {
    for (final previous in [true, false]) {
      testWidgets(
        '$mode pulls ${previous ? 'previous' : 'next'} without stretching',
        (tester) async {
          var switched = 0;
          await _mountPullReader(
            tester,
            mode: mode,
            onPrevious: () => switched += previous ? 1 : 100,
            onNext: () => switched += previous ? 100 : 1,
          );
          final before = tester.getRect(find.byKey(_pageKey));
          final sign =
              (previous ? 1.0 : -1.0) *
              (mode == ReadingMode.rightToLeft ? -1 : 1);
          final step = mode == ReadingMode.continuous
              ? Offset(0, sign * 30)
              : Offset(sign * 30, 0);
          final gesture = await tester.startGesture(before.center);
          // The first movement resolves Flutter's scroll gesture arena.
          await gesture.moveBy(step);
          await tester.pump();
          await gesture.moveBy(step);
          await tester.pump();
          final label = previous ? '上一章' : '下一章';
          expect(find.text('继续拉动进入$label'), findsOneWidget);
          final title = find.text(
            previous ? 'Previous chapter title' : 'Next chapter title',
          );
          expect(title, findsOneWidget);
          final moved = tester.getRect(find.byKey(_pageKey));
          expect(moved.size, before.size);
          expect(moved.topLeft, isNot(before.topLeft));
          final titleCenter = tester.getCenter(title);
          if (mode == ReadingMode.continuous) {
            expect(
              previous
                  ? titleCenter.dy < moved.top
                  : titleCenter.dy > moved.bottom,
              isTrue,
            );
          } else {
            final left = sign > 0;
            expect(
              left ? titleCenter.dx < moved.left : titleCenter.dx > moved.right,
              isTrue,
            );
          }
          await gesture.moveBy(step * 2);
          await tester.pump();
          expect(find.text('松开进入$label'), findsOneWidget);
          expect(switched, 0);
          await gesture.up();
          await tester.pumpAndSettle();
          expect(switched, 1);
          expect(tester.getRect(find.byKey(_pageKey)), before);
          expect(title, findsNothing);
        },
      );
    }
  }

  testWidgets('reversing a pull consumes the gap before scrolling pages', (
    tester,
  ) async {
    final controller = ScrollController(initialScrollOffset: 600);
    addTearDown(controller.dispose);
    var switched = 0;
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: ReaderChapterEdges(
          mode: ReadingMode.continuous,
          atStart: false,
          atEnd: true,
          locked: false,
          controlsVisible: true,
          switching: false,
          hasNext: true,
          onNext: () => switched++,
          child: ListView(
            controller: controller,
            itemExtent: 600,
            children: const [Text('First page'), Text('Last page')],
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(400, 300));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(find.text('松开进入下一章'), findsOneWidget);
    await gesture.moveBy(const Offset(0, 50));
    await tester.pump();
    expect(controller.offset, 600);
    expect(find.text('继续拉动进入下一章'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(switched, 0);
  });

  testWidgets('short pull returns without changing chapters', (tester) async {
    var switched = 0;
    await _mountPullReader(tester, onNext: () => switched++);
    final before = tester.getRect(find.byKey(_pageKey));
    final gesture = await tester.startGesture(before.center);
    await gesture.moveBy(const Offset(0, -25));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(find.text('继续拉动进入下一章'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(switched, 0);
    expect(tester.getRect(find.byKey(_pageKey)), before);
  });

  for (final previous in [true, false]) {
    testWidgets(
      'missing ${previous ? 'previous' : 'next'} chapter is shown in the gap',
      (tester) async {
        var switched = 0;
        await _mountPullReader(
          tester,
          hasPrevious: false,
          hasNext: false,
          onPrevious: () => switched++,
          onNext: () => switched++,
        );
        final before = tester.getRect(find.byKey(_pageKey));
        final gesture = await tester.startGesture(before.center);
        await gesture.moveBy(Offset(0, previous ? 40 : -40));
        await tester.pump();
        await gesture.moveBy(Offset(0, previous ? 100 : -100));
        await tester.pump();
        expect(find.text(previous ? '已是第一章' : '已是最后一章'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(switched, 0);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.getRect(find.byKey(_pageKey)), before);
      },
    );
  }

  for (final block in ['cancel', 'multi-touch', 'locked', 'switching']) {
    testWidgets('$block prevents pull chapter switching', (tester) async {
      var switched = 0;
      await _mountPullReader(
        tester,
        locked: block == 'locked',
        switching: block == 'switching',
        onNext: () => switched++,
      );
      final gesture = await tester.startGesture(const Offset(400, 300));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      final second = block == 'multi-touch'
          ? await tester.startGesture(const Offset(450, 300), pointer: 2)
          : null;
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      if (block != 'cancel') {
        expect(find.text('松开进入下一章'), findsNothing);
      }
      if (block == 'cancel') {
        await gesture.cancel();
      } else {
        await gesture.up();
      }
      await second?.up();
      await tester.pumpAndSettle();
      expect(switched, 0);
      expect(find.text('松开进入下一章'), findsNothing);
      await _mountPullReader(tester, onNext: () => switched++);
      final retry = await tester.startGesture(const Offset(400, 300));
      await retry.moveBy(const Offset(0, -40));
      await tester.pump();
      await retry.moveBy(const Offset(0, -100));
      await tester.pump();
      expect(find.text('松开进入下一章'), findsOneWidget);
      await retry.up();
      await tester.pumpAndSettle();
      expect(switched, 1);
    });
  }

  testWidgets(
    'chapter actions retain visibility, locking and switching rules',
    (tester) async {
      final direction = ValueNotifier(0);
      addTearDown(direction.dispose);
      var locked = false;
      var controls = false;
      var switching = false;
      var next = 0;
      var previous = 0;
      Future<void> mount() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(ColorScheme.fromSeed(seedColor: Colors.pink)),
            home: SafeArea(
              child: ValueListenableBuilder(
                valueListenable: direction,
                builder: (_, value, _) => ReaderChapterEdges(
                  mode: ReadingMode.leftToRight,
                  atStart: true,
                  atEnd: true,
                  pageDirection: value,
                  locked: locked,
                  controlsVisible: controls,
                  switching: switching,
                  hasPrevious: true,
                  hasNext: true,
                  onPrevious: () => previous++,
                  onNext: () => next++,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mount();
      expect(find.byType(FloatingActionButton), findsNothing);
      direction.value = 1;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('下一章'));
      expect(next, 1);
      switching = true;
      await mount();
      expect(
        tester
            .widget<FloatingActionButton>(find.byType(FloatingActionButton))
            .onPressed,
        isNull,
      );
      switching = false;
      locked = true;
      await mount();
      expect(find.byType(FloatingActionButton), findsNothing);
      locked = false;
      controls = true;
      await mount();
      expect(find.byType(FloatingActionButton), findsNothing);
      controls = false;
      direction.value = -1;
      await mount();
      await tester.tap(find.byTooltip('上一章'));
      expect(previous, 1);
    },
  );

  testWidgets('chapter FAB stays above snackbars and within the safe area', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    final direction = ValueNotifier(0);
    addTearDown(direction.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(ColorScheme.fromSeed(seedColor: Colors.pink)),
        home: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: direction,
            builder: (_, value, _) => ReaderChapterEdges(
              mode: ReadingMode.leftToRight,
              atStart: false,
              atEnd: true,
              pageDirection: value,
              locked: false,
              controlsVisible: false,
              switching: false,
              hasNext: true,
              onNext: () {},
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    direction.value = 1;
    await tester.pumpAndSettle();
    final button = find.byType(FloatingActionButton);
    final before = tester.getRect(button);
    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(before.bottom, lessThanOrEqualTo(screenHeight - 24 - 16));
    ScaffoldMessenger.of(tester.element(button)).showSnackBar(
      const SnackBar(content: Text('Notice'), duration: Duration(minutes: 1)),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(button).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(SnackBar)).top - 16),
    );
    direction.value = 0;
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    expect(find.text('Notice'), findsOneWidget);
    direction.value = 1;
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
    expect(
      tester.getRect(button).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(SnackBar)).top - 16),
    );
  });
}
