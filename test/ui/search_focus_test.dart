import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/search/search_input.dart';
import 'package:oho/ui/search/search_suggestions.dart';

Future<void> _pumpSearch(
  WidgetTester tester, {
  required TextEditingController input,
  required FocusNode focusNode,
  required Widget body,
  bool suggestions = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: SearchInput(
              controller: input,
              focusNode: focusNode,
              autofocus: true,
              clearable: true,
              enabled: true,
              onSubmit: (_) {},
            ),
          ),
          body: suggestions
              ? SearchSuggestions(
                  input: input,
                  focusNode: focusNode,
                  child: body,
                )
              : body,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late TextEditingController input;
  late FocusNode focusNode;

  setUp(() {
    input = TextEditingController();
    focusNode = FocusNode();
  });

  tearDown(() {
    input.dispose();
    focusNode.dispose();
  });

  testWidgets('blank space dismisses autofocus until the input is tapped', (
    tester,
  ) async {
    await _pumpSearch(
      tester,
      input: input,
      focusNode: focusNode,
      body: const SizedBox.expand(),
    );
    expect(focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tapAt(const Offset(400, 500));
    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('touch outside the input dismisses without clearing the query', (
    tester,
  ) async {
    input.text = 'Existing query';
    await _pumpSearch(
      tester,
      input: input,
      focusNode: focusNode,
      suggestions: false,
      body: const SizedBox.expand(),
    );
    final selection = input.selection;
    await tester.tapAt(const Offset(400, 500), kind: PointerDeviceKind.touch);
    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(input.text, 'Existing query');
    expect(input.selection, selection);
  });

  testWidgets('dragging the content dismisses the keyboard', (tester) async {
    await _pumpSearch(
      tester,
      input: input,
      focusNode: focusNode,
      body: ListView(children: const [SizedBox(height: 2000)]),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('input-region actions retain focus and receive their taps', (
    tester,
  ) async {
    var tapped = false;
    await _pumpSearch(
      tester,
      input: input,
      focusNode: focusNode,
      body: TextFieldTapRegion(
        child: Center(
          child: TextButton(
            onPressed: () => tapped = true,
            child: const Text('Suggestion'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Suggestion'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });
}
