import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';

void main() {
  for (final destructive in [false, true]) {
    testWidgets('confirmation uses the shared destructive=$destructive style', (
      tester,
    ) async {
      final colors = ColorScheme.fromSeed(seedColor: Colors.pink);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: colors),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showConfirmationDialog(
                  context,
                  title: 'Continue?',
                  destructive: destructive,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final button = find.byType(FilledButton);
      final material = tester.widget<Material>(
        find.descendant(of: button, matching: find.byType(Material)).first,
      );
      expect(material.color, destructive ? colors.error : colors.primary);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
        isNull,
      );
    });
  }
  for (final action in ['confirm', 'cancel', 'dismiss']) {
    testWidgets('confirmation returns the $action result', (tester) async {
      bool? result;
      var completed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showConfirmationDialog(
                    context,
                    title: 'Delete items?',
                    message: 'This cannot be undone.',
                    confirmLabel: 'Delete',
                    destructive: true,
                  );
                  completed = true;
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Delete items?'), findsOneWidget);
      expect(find.text('This cannot be undone.'), findsOneWidget);
      if (action == 'dismiss') {
        await tester.tapAt(const Offset(8, 8));
      } else {
        await tester.tap(find.text(action == 'confirm' ? 'Delete' : '取消'));
      }
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(
        result,
        action == 'confirm'
            ? true
            : action == 'cancel'
            ? false
            : null,
      );
    });
  }
}
