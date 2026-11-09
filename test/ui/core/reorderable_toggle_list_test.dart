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
    expect(moved, (0, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('holding the handle does not block reordering', (tester) async {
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

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).first),
    );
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
