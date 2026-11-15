import 'package:flutter_test/flutter_test.dart';
import 'package:oho/ui/reader/page_selection.dart';

void main() {
  test('top selects first even when center is inside second', () {
    expect(
      selectReadingPage([
        (index: 0, leading: 0.0, trailing: .1),
        (index: 1, leading: .1, trailing: .9),
        (index: 2, leading: .9, trailing: 1.4),
      ], 3),
      0,
    );
  });
  test('bottom selects final even when center is inside penultimate', () {
    expect(
      selectReadingPage([
        (index: 1, leading: -.2, trailing: .9),
        (index: 2, leading: .9, trailing: 1.0),
      ], 3),
      2,
    );
  });
  test('middle selects image crossing center, not top edge', () {
    expect(
      selectReadingPage([
        (index: 1, leading: -.2, trailing: .1),
        (index: 2, leading: .1, trailing: .9),
        (index: 3, leading: .9, trailing: 1.4),
      ], 5),
      2,
    );
  });
  test('whole chapter fits: first takes precedence over last', () {
    expect(
      selectReadingPage([
        (index: 0, leading: 0.0, trailing: .2),
        (index: 1, leading: .2, trailing: .4),
      ], 2),
      0,
    );
  });
  test('single tall image and empty layout are safe', () {
    expect(selectReadingPage([(index: 0, leading: -2.0, trailing: 2.0)], 1), 0);
    expect(selectReadingPage([], 0), 0);
  });
}
