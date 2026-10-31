import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/source/call_budget.dart';

void main() {
  // No JS engine: verify the user-interaction clock independently of its adapter.
  test('Interactive wait does not consume the hook budget', () async {
    final expired = Completer<void>();
    final budget = SourceCallBudget(
      const Duration(milliseconds: 100),
      expired.complete,
      paused: true,
    );
    addTearDown(budget.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(expired.isCompleted, false);
    budget.resume();
    budget.pause();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(expired.isCompleted, false);
    budget.resume();
    await expired.future.timeout(const Duration(seconds: 2));
  });

  test('Disposal prevents an outstanding timeout from firing', () async {
    var expired = false;
    final budget = SourceCallBudget(
      const Duration(milliseconds: 10),
      () => expired = true,
    );
    budget.dispose();
    budget.resume();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(expired, false);
  });
}
