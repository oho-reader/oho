import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/zoomable_viewport.dart';

void main() {
  testWidgets('clamps double-tap zoom inside viewport and toggles back to 1x', (
    tester,
  ) async {
    final controller = TransformationController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 300,
              child: ZoomableViewport(
                controller: controller,
                child: const ColoredBox(color: Colors.blue),
              ),
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byType(ZoomableViewport));
    final corner = rect.topLeft + const Offset(5, 5);
    await tester.tapAt(corner);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(corner);
    await tester.pumpAndSettle();

    expect(controller.value.getMaxScaleOnAxis(), closeTo(2.5, 0.01));
    final tx = controller.value.entry(0, 3);
    final ty = controller.value.entry(1, 3);
    expect(tx, inInclusiveRange(-200 * 1.5, 0));
    expect(ty, inInclusiveRange(-300 * 1.5, 0));

    await tester.tapAt(corner);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(corner);
    await tester.pumpAndSettle();

    expect(controller.value.getMaxScaleOnAxis(), closeTo(1.0, 0.01));
  });
}
