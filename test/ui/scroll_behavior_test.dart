import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/app_theme.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('$platform keeps ordinary content fixed at scroll boundaries', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          scrollBehavior: const AppScrollBehavior(),
          home: Scaffold(
            body: ListView.builder(
              controller: controller,
              itemExtent: 100,
              itemCount: 20,
              itemBuilder: (_, index) => Text('Item $index'),
            ),
          ),
        ),
      );
      for (final end in [false, true]) {
        controller.jumpTo(end ? controller.position.maxScrollExtent : 0);
        await tester.pumpAndSettle();
        final item = find.text(end ? 'Item 19' : 'Item 0');
        final before = tester.getRect(item);
        final gesture = await tester.startGesture(const Offset(400, 300));
        await gesture.moveBy(Offset(0, end ? -60 : 60));
        await tester.pump();
        await gesture.moveBy(Offset(0, end ? -100 : 100));
        await tester.pump();
        expect(tester.getRect(item), before);
        expect(find.byType(StretchingOverscrollIndicator), findsNothing);
        expect(find.byType(GlowingOverscrollIndicator), findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getRect(item), before);
      }
    });
  }
}
