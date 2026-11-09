import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/chapter_edges.dart';
import 'package:oho/ui/theme.dart';

void main() {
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
