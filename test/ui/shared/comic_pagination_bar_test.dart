import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/pagination.dart';
import 'package:oho/ui/shared/comic_pagination_bar.dart';

void main() {
  late List<int> jumps;
  late ComicPaginationState state;

  setUp(() {
    jumps = [];
    state = ComicPaginationState(
      pages: {2: ComicPage(items: [])},
      index: 2,
      totalPages: 10,
    );
  });

  Widget app() => MaterialApp(
    home: Scaffold(
      bottomNavigationBar: ComicPaginationBar(
        state: state,
        onPrevious: () {},
        onNext: () {},
        onJump: jumps.add,
      ),
    ),
  );

  Future<void> open(WidgetTester tester, {String label = '第3/10页'}) async {
    await tester.pumpWidget(app());
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Dialog selects current page, focuses a numeric keyboard and accepts valid input',
    (tester) async {
      await open(tester);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '3');
      expect(
        field.controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(field.keyboardType, TextInputType.number);
      expect(field.decoration!.helperText, '共10页');
      await tester.enterText(find.byType(TextFormField), '10');
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(jumps, [10]);
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets('Invalid values show inline errors without closing or jumping', (
    tester,
  ) async {
    await open(tester);
    for (final input in [
      '',
      '0',
      '-1',
      '11',
      '1.5',
      'abc',
      '1e1',
      '+2',
      '999999999999999999999999',
    ]) {
      await tester.enterText(find.byType(TextFormField), input);
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(find.text('无效的页码'), findsOneWidget, reason: input);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(jumps, isEmpty);
    }
    await tester.enterText(find.byType(TextFormField), ' 2 ');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(jumps, [2]);
  });

  testWidgets('Keyboard submission shares validation and confirms once', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextFormField), '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(jumps, isEmpty);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '7');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(jumps, [7]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Unknown total checks positive integers but has no upper bound', (
    tester,
  ) async {
    state = ComicPaginationState(pages: {0: ComicPage(items: [])});
    await open(tester, label: '第1页');
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration!.helperText,
      isNull,
    );
    for (final value in ['0', '-3', '2.5', '']) {
      await tester.enterText(find.byType(TextFormField), value);
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(jumps, isEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('无效的页码'), findsOneWidget);
    }
    await tester.enterText(find.byType(TextFormField), '10000');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(jumps, [10000]);
  });

  testWidgets('Single-page total displays the count instead of a range', (
    tester,
  ) async {
    state = ComicPaginationState(
      pages: {0: ComicPage(items: [])},
      totalPages: 1,
    );
    await open(tester, label: '第1/1页');
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration!.helperText,
      '共1页',
    );
    await tester.enterText(find.byType(TextFormField), '2');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('无效的页码'), findsOneWidget);
    expect(jumps, isEmpty);
  });

  testWidgets('Cancel and barrier dismissal never jump', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextFormField), '7');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(jumps, isEmpty);
    await tester.tap(find.text('第3/10页'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(jumps, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Loading and uninitialized state disable the page button', (
    tester,
  ) async {
    for (final value in [
      const ComicPaginationState(),
      const ComicPaginationState(loading: true),
    ]) {
      state = value;
      await tester.pumpWidget(app());
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '第1页'))
            .onPressed,
        isNull,
      );
    }
  });

  testWidgets('Error on target retains all applicable navigation controls', (
    tester,
  ) async {
    state = const ComicPaginationState(index: 4, error: 'offline');
    await open(tester, label: '第5页');
    await tester.enterText(find.byType(TextFormField), '2');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(jumps, [2]);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '上一页'))
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '下一页'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'A source or query state change invalidates an already open dialog',
    (tester) async {
      await open(tester);
      state = ComicPaginationState(
        pages: {0: ComicPage(items: [])},
        totalPages: 1,
      );
      await tester.pumpWidget(app());
      await tester.enterText(find.byType(TextFormField), '7');
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(jumps, isEmpty);
    },
  );
}
