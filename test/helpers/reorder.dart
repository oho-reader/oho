import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/reorderable_item.dart';
import 'package:oho/ui/app_theme.dart';

Future<void> holdAndDragRow(
  WidgetTester tester,
  Finder target,
  double distance,
) async {
  expect(
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderStart,
    reorderStarted,
  );
  final pressColor = reorderPressColor(tester.element(target));
  final gesture = await tester.startGesture(tester.getCenter(target));
  await tester.pump();
  expect(
    find.byWidgetPredicate(
      (widget) => widget is ColoredBox && widget.color == pressColor,
    ),
    findsOneWidget,
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  final colors = Theme.of(tester.element(target)).colorScheme;
  final selectedColor = Color.alphaBlend(
    colors.onSurface.withValues(alpha: 0.12),
    colors.surface,
  );
  expect(
    find.byWidgetPredicate(
      (widget) => widget is Material && widget.color == selectedColor,
    ),
    findsOneWidget,
  );
  for (var step = 0; step < 10; step++) {
    await gesture.moveBy(Offset(0, distance / 10));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
}
