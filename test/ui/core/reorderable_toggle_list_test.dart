import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';

void main() {
  testWidgets('toggle and drag actions identify the selected entry', (
    tester,
  ) async {
    final entries = [
      const ToggleListEntry(id: 'one', title: 'One', enabled: true),
      const ToggleListEntry(id: 'two', title: 'Two', enabled: false),
    ];
    (String, bool)? changed;
    (int, int)? moved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorderableToggleList(
            entries: entries,
            onChanged: (id, enabled) => changed = (id, enabled),
            onReorder: (from, to) => moved = (from, to),
          ),
        ),
      ),
    );
    expect(find.text('One'), findsOneWidget);
    expect(find.byTooltip('拖动排序'), findsNWidgets(2));
    await tester.tap(find.byType(Switch).last);
    expect(changed, ('two', true));
    await tester.drag(
      find.byIcon(Icons.drag_handle).first,
      const Offset(0, 200),
    );
    await tester.pumpAndSettle();
    expect(moved, isNull);

    // Holding a switch must not start a reorder.
    final switchGesture = await tester.startGesture(
      tester.getCenter(find.byType(Switch).first),
    );
    await tester.pump(const Duration(seconds: 1));
    await switchGesture.moveBy(const Offset(0, 200));
    await tester.pumpAndSettle();
    await switchGesture.up();
    await tester.pumpAndSettle();
    expect(moved, isNull);
    expect(tester.takeException(), isNull);
  });

  for (final target in ['handle', 'title', 'blank area']) {
    testWidgets('holding the $target starts reordering', (tester) async {
      var entries = [
        const ToggleListEntry(id: 'one', title: 'One', enabled: true),
        const ToggleListEntry(id: 'two', title: 'Two', enabled: false),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ReorderableToggleList(
                entries: entries,
                onChanged: (_, _) {},
                onReorder: (from, to) => setState(() {
                  entries = [...entries];
                  entries.insert(to, entries.removeAt(from));
                }),
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(switch (target) {
        'handle' => tester.getCenter(find.byIcon(Icons.drag_handle).first),
        'title' => tester.getCenter(find.text('One')),
        _ =>
          tester.getTopRight(find.byType(ListTile).first) +
              const Offset(-8, 28),
      });
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('拖动排序'), findsNothing);
      await gesture.moveBy(const Offset(0, 24));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 100));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('Two')).dy,
        lessThan(tester.getTopLeft(find.text('One')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('long press highlights the whole item in $brightness', (
      tester,
    ) async {
      final colors = ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: brightness,
      );
      final selectedColor = Color.alphaBlend(
        colors.onSurface.withValues(alpha: 0.12),
        colors.surface,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: colors),
          home: Scaffold(
            body: ReorderableToggleList(
              entries: const [
                ToggleListEntry(id: 'one', title: 'One', enabled: true),
                ToggleListEntry(id: 'two', title: 'Two', enabled: false),
              ],
              onChanged: (_, _) {},
              onReorder: (_, _) {},
            ),
          ),
        ),
      );
      final highlighted = find.byWidgetPredicate(
        (widget) => widget is Material && widget.color == selectedColor,
      );
      expect(highlighted, findsNothing);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('One')),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(highlighted, findsOneWidget);
      // Feedback appears before any movement and includes the trailing control.
      expect(
        find.descendant(of: highlighted, matching: find.byType(Switch)),
        findsOneWidget,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(highlighted, findsNothing);
    });
  }

  testWidgets('swiping the row scrolls without reordering', (tester) async {
    var reordered = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorderableToggleList(
            entries: [
              for (var i = 0; i < 30; i++)
                ToggleListEntry(id: '$i', title: 'Entry $i', enabled: true),
            ],
            onChanged: (_, _) {},
            onReorder: (_, _) => reordered = true,
          ),
        ),
      ),
    );
    final before = tester.getTopLeft(find.text('Entry 5')).dy;
    await tester.drag(find.text('Entry 5'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Entry 5')).dy, lessThan(before));
    expect(reordered, isFalse);
  });

  testWidgets('empty settings list remains valid', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorderableToggleList(
            entries: const [],
            onChanged: (_, _) {},
            onReorder: (_, _) {},
          ),
        ),
      ),
    );
    expect(find.byType(Switch), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
