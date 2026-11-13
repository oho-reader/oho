import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/reorderable_item.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';
import 'package:oho/ui/app_theme.dart';

Finder _pressed(WidgetTester tester) {
  final color = reorderPressColor(tester.element(find.text('Entry 0')));
  return find.byWidgetPredicate(
    (widget) => widget is ColoredBox && widget.color == color,
  );
}

Future<void> _mount(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(
        ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness),
      ),
      home: Scaffold(
        body: ReorderableToggleList(
          entries: [
            for (var i = 0; i < 30; i++)
              ToggleListEntry(id: '$i', title: 'Entry $i', enabled: true),
          ],
          onChanged: (_, _) {},
          onReorder: (_, _) {},
        ),
      ),
    ),
  );
}

void main() {
  final haptics = <MethodCall>[];
  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') haptics.add(call);
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  for (final brightness in Brightness.values) {
    testWidgets('press and long press have distinct feedback in $brightness', (
      tester,
    ) async {
      await _mount(tester, brightness: brightness);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Entry 0')),
      );
      await tester.pump();
      final pressed = _pressed(tester);
      expect(pressed, findsOneWidget);
      // The press tint includes the whole row, not only the title or handle.
      expect(
        tester
            .getRect(pressed)
            .contains(tester.getCenter(find.byType(Switch).first)),
        isTrue,
      );
      expect(haptics, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      expect(pressed, findsOneWidget);
      expect(haptics, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(haptics.map((call) => call.arguments), [
        'HapticFeedbackType.selectionClick',
      ]);
      final colors = Theme.of(tester.element(find.text('Entry 0'))).colorScheme;
      final selected = find.byWidgetPredicate(
        (widget) =>
            widget is Material &&
            widget.elevation == 6 &&
            widget.color ==
                Color.alphaBlend(
                  colors.onSurface.withValues(alpha: 0.12),
                  colors.surface,
                ),
      );
      expect(selected, findsOneWidget);
      await gesture.moveBy(const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(haptics.length, 1);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pressed(tester), findsNothing);
      expect(selected, findsNothing);
    });
  }

  for (final cancel in [false, true]) {
    testWidgets(
      '${cancel ? 'cancelling' : 'releasing'} a press clears feedback without haptics',
      (tester) async {
        await _mount(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Entry 0')),
        );
        await tester.pump();
        expect(_pressed(tester), findsOneWidget);
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await tester.pump(const Duration(seconds: 1));
        expect(_pressed(tester), findsNothing);
        expect(haptics, isEmpty);
      },
    );
  }

  testWidgets('starting a scroll clears the press without arming a drag', (
    tester,
  ) async {
    await _mount(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Entry 5')),
    );
    await tester.pump();
    expect(_pressed(tester), findsOneWidget);
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(seconds: 1));
    expect(_pressed(tester), findsNothing);
    expect(haptics, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('switches do not trigger item press or reorder feedback', (
    tester,
  ) async {
    await _mount(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(Switch).first),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(_pressed(tester), findsNothing);
    expect(haptics, isEmpty);
    await gesture.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('disabled drag regions have no press or haptic feedback', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorderableListView(
            buildDefaultDragHandles: false,
            onReorderItem: (_, _) {},
            onReorderStart: reorderStarted,
            children: const [
              ReorderablePressFeedback(
                key: ValueKey('item'),
                child: ReorderablePressRegion(
                  index: 0,
                  enabled: false,
                  child: ListTile(title: Text('Entry 0')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Entry 0')),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(_pressed(tester), findsNothing);
    expect(haptics, isEmpty);
    await gesture.up();
  });
}
