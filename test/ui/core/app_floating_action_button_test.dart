import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/app_floating_action_button.dart';
import 'package:oho/ui/app_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'FAB follows the $brightness app theme and invokes its action',
      (tester) async {
        final colors = ColorScheme.fromSeed(
          seedColor: Colors.pink,
          brightness: brightness,
        );
        var presses = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(colors),
            home: Scaffold(
              floatingActionButton: AppFloatingActionButton(
                heroTag: 'refresh',
                tooltip: 'Refresh',
                icon: Icons.refresh,
                onPressed: () => presses++,
              ),
            ),
          ),
        );
        final button = find.byType(FloatingActionButton);
        expect(tester.getSize(button), const Size(56, 56));
        final material = tester.widget<Material>(
          find.descendant(of: button, matching: find.byType(Material)).first,
        );
        expect(material.color, colors.primaryContainer);
        expect(
          material.shape,
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        );
        expect(material.elevation, 6);
        await tester.tap(find.byTooltip('Refresh'));
        expect(presses, 1);
      },
    );
  }

  testWidgets('disabled FAB does not invoke an action', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(ColorScheme.fromSeed(seedColor: Colors.pink)),
        home: const Scaffold(
          floatingActionButton: AppFloatingActionButton(
            heroTag: 'next',
            tooltip: 'Next',
            icon: Icons.skip_next,
            onPressed: null,
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .onPressed,
      isNull,
    );
    expect(find.byTooltip('Next'), findsOneWidget);
  });
}
