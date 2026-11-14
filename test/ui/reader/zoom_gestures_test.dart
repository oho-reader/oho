import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/reader/reader_zoom_view.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    bool longPress = false,
    bool doubleTap = true,
    ValueChanged<Offset>? onTap,
    VoidCallback? onToggle,
    ValueChanged<bool>? onLock,
    ValueChanged<bool>? onTemporary,
    ValueChanged<double>? onScroll,
  }) => tester.pumpWidget(
    MaterialApp(
      home: ReaderZoomView(
        longPressZoom: longPress,
        doubleTapZoom: doubleTap,
        onTap: onTap ?? (_) {},
        onToggleControls: onToggle ?? () {},
        onScrollLockChanged: onLock ?? (_) {},
        onTemporaryZoomChanged: onTemporary,
        onTemporaryScroll: onScroll,
        child: const ColoredBox(color: Colors.black),
      ),
    ),
  );

  TransformationController transform(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!;

  Future<void> doubleTap(WidgetTester tester, Offset point) async {
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(point);
    await tester.pumpAndSettle();
  }

  testWidgets('double tap zoom defaults on and toggles at the touch point', (
    tester,
  ) async {
    await mount(tester);
    await doubleTap(tester, const Offset(200, 250));
    expect(transform(tester).value.getMaxScaleOnAxis(), 2.5);
    expect(transform(tester).value.entry(0, 3), -300);
    expect(transform(tester).value.entry(1, 3), -375);
    await doubleTap(tester, const Offset(200, 250));
    expect(transform(tester).value, Matrix4.identity());
  });

  testWidgets(
    'disabled double tap toggles controls twice without a single tap',
    (tester) async {
      var toggles = 0;
      var taps = 0;
      await mount(
        tester,
        doubleTap: false,
        onToggle: () => toggles++,
        onTap: (_) => taps++,
      );
      await doubleTap(tester, const Offset(50, 200));
      expect(toggles, 2);
      expect(taps, 0);
      expect(transform(tester).value, Matrix4.identity());
    },
  );

  testWidgets('long press is opt in', (tester) async {
    await mount(tester);
    final gesture = await tester.startGesture(const Offset(200, 250));
    await tester.pump(const Duration(milliseconds: 600));
    expect(transform(tester).value, Matrix4.identity());
    await gesture.up();
    await tester.pumpAndSettle();
  });

  for (final cancel in [false, true]) {
    testWidgets(
      'temporary zoom drags within bounds and restores on ${cancel ? 'cancel' : 'release'}',
      (tester) async {
        var taps = 0;
        final locks = <bool>[];
        final temporary = <bool>[];
        await mount(
          tester,
          longPress: true,
          onTap: (_) => taps++,
          onLock: locks.add,
          onTemporary: temporary.add,
        );
        final gesture = await tester.startGesture(const Offset(200, 250));
        await tester.pump(const Duration(milliseconds: 600));
        expect(transform(tester).value.getMaxScaleOnAxis(), 2.5);
        expect(locks, [true]);
        await gesture.moveBy(const Offset(30, 40));
        await tester.pump();
        expect(transform(tester).value.entry(0, 3), -270);
        expect(transform(tester).value.entry(1, 3), -335);
        await gesture.moveBy(const Offset(2000, 2000));
        await tester.pump();
        expect(transform(tester).value.entry(0, 3), 0);
        expect(transform(tester).value.entry(1, 3), 0);
        await gesture.moveBy(const Offset(-4000, -4000));
        await tester.pump();
        final size = tester.getSize(find.byType(ReaderZoomView));
        expect(transform(tester).value.entry(0, 3), -size.width * 1.5);
        expect(transform(tester).value.entry(1, 3), -size.height * 1.5);
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await tester.pumpAndSettle();
        expect(transform(tester).value, Matrix4.identity());
        expect(locks, [true, false]);
        expect(temporary, [true, false]);
        expect(taps, 0);
      },
    );
  }

  testWidgets('continuous pan requests only overflow beyond the viewport', (
    tester,
  ) async {
    final offsets = <double>[];
    await mount(tester, longPress: true, onScroll: offsets.add);
    final gesture = await tester.startGesture(const Offset(200, 250));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 500));
    await tester.pump();
    expect(offsets, [-50]);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('an already zoomed image ignores long press', (tester) async {
    final temporary = <bool>[];
    await mount(tester, longPress: true, onTemporary: temporary.add);
    await doubleTap(tester, const Offset(200, 250));
    final before = transform(tester).value.clone();
    final gesture = await tester.startGesture(const Offset(200, 250));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(temporary, isEmpty);
    expect(transform(tester).value, before);
  });

  testWidgets(
    'a second pointer cancels temporary zoom without triggering a tap',
    (tester) async {
      var taps = 0;
      final temporary = <bool>[];
      await mount(
        tester,
        longPress: true,
        onTap: (_) => taps++,
        onTemporary: temporary.add,
      );
      final first = await tester.startGesture(
        const Offset(200, 250),
        pointer: 1,
      );
      await tester.pump(const Duration(milliseconds: 600));
      final second = await tester.startGesture(
        const Offset(300, 250),
        pointer: 2,
      );
      await tester.pump();
      expect(transform(tester).value, Matrix4.identity());
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(temporary, [true, false]);
      expect(taps, 0);
      await doubleTap(tester, const Offset(200, 250));
      expect(transform(tester).value.getMaxScaleOnAxis(), 2.5);
    },
  );

  testWidgets('ordinary drag is not captured by long press', (tester) async {
    final temporary = <bool>[];
    await mount(tester, longPress: true, onTemporary: temporary.add);
    await tester.dragFrom(const Offset(200, 250), const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 600));
    expect(temporary, isEmpty);
    expect(transform(tester).value, Matrix4.identity());
  });
}
