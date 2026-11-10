import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/search/justified_choices.dart';

Future<void> _pump(
  WidgetTester tester, {
  double width = 250,
  TextDirection direction = TextDirection.ltr,
  List<double> widths = const [70, 100, 80, 60, 90],
}) => tester.pumpWidget(
  Directionality(
    textDirection: direction,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: JustifiedChoices(
          children: [
            for (var i = 0; i < widths.length; i++)
              SizedBox(key: ValueKey(i), width: widths[i], height: 48),
          ],
        ),
      ),
    ),
  ),
);

Rect _rect(WidgetTester tester, int index) =>
    tester.getRect(find.byKey(ValueKey(index)));

void main() {
  testWidgets('fills completed rows without changing natural wrapping', (
    tester,
  ) async {
    await _pump(tester);
    expect(_rect(tester, 0), const Rect.fromLTWH(0, 0, 106, 48));
    expect(_rect(tester, 1), const Rect.fromLTWH(114, 0, 136, 48));
    expect(_rect(tester, 2).top, 48);
    expect(_rect(tester, 4).right, 246);
    // The last three items fit naturally, so the final row stays unstretched.
    expect(_rect(tester, 2).width, 80);
    expect(_rect(tester, 3).width, 60);
    expect(_rect(tester, 4).width, 90);
  });

  testWidgets('last row keeps natural widths and starts on the left', (
    tester,
  ) async {
    await _pump(tester, widths: [70, 100, 90]);
    expect(_rect(tester, 1).right, 250);
    expect(_rect(tester, 2), const Rect.fromLTWH(0, 48, 90, 48));
  });

  testWidgets('reflows on resize and constrains oversized choices', (
    tester,
  ) async {
    await _pump(tester, widths: [70, 100, 90]);
    await _pump(tester, width: 400, widths: [70, 100, 90]);
    expect(_rect(tester, 2).top, 0);
    expect(_rect(tester, 0).width, 70);
    await _pump(tester, width: 100, widths: [500, 60]);
    expect(_rect(tester, 0).width, 100);
    expect(_rect(tester, 1).top, 48);
    expect(tester.takeException(), isNull);
  });

  testWidgets('supports directional layout and empty choices', (tester) async {
    await _pump(tester, direction: TextDirection.rtl, widths: [70, 100, 90]);
    expect(_rect(tester, 0).right, 250);
    expect(_rect(tester, 1).left, 0);
    expect(_rect(tester, 2).right, 250);
    await _pump(tester, widths: []);
    expect(tester.getSize(find.byType(JustifiedChoices)), const Size(250, 0));
    expect(tester.takeException(), isNull);
  });
}
