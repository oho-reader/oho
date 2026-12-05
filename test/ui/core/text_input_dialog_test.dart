import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/text_input_dialog.dart';

void main() {
  testWidgets('validates input and submits parsed value on enter', (
    tester,
  ) async {
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showTextInputDialog<int>(
                  context,
                  title: '跳转',
                  initialValue: '2',
                  selectAll: true,
                  validator: (text) =>
                      int.tryParse(text.trim()) == null ? '无效数字' : null,
                  parse: (text) => int.parse(text.trim()),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('确认'));
    await tester.pump();
    expect(find.text('无效数字'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(find.byType(TextField), '12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 12);
  });

  testWidgets('toggles secret visibility when secret is true', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTextInputDialog<String>(
                context,
                title: '密码',
                secret: true,
                outlined: true,
                parse: (text) => text,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isFalse,
    );
  });
}
