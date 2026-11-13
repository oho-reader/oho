import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/app_resources.dart';

void main() {
  test('releases in reverse order and awaits each dependency', () async {
    final resources = AppResources();
    final events = <String>[];
    final stopped = Completer<void>();
    resources.own(() => events.add('database'));
    resources.own(() async {
      events.add('worker stopping');
      await stopped.future;
      events.add('worker stopped');
    });
    final closing = resources.close();
    await Future<void>.delayed(Duration.zero);
    expect(events, ['worker stopping']);
    stopped.complete();
    await closing;
    expect(events, ['worker stopping', 'worker stopped', 'database']);
  });

  test(
    'failed cleanup does not skip resources and preserves the first error',
    () async {
      final resources = AppResources();
      final events = <String>[];
      final first = StateError('worker failed');
      resources.own(() {
        events.add('database');
        throw StateError('database failed');
      });
      resources.own(() async {
        events.add('worker');
        throw first;
      });
      await expectLater(resources.close(), throwsA(same(first)));
      expect(events, ['worker', 'database']);
    },
  );

  test(
    'closing is idempotent, including synchronous cleanup reentry',
    () async {
      final resources = AppResources();
      var count = 0;
      Future<void>? reentered;
      resources.own(() {
        count++;
        reentered = resources.close();
      });
      final closing = resources.close();
      expect(resources.close(), same(closing));
      await closing;
      expect(reentered, same(closing));
      expect(resources.close(), same(closing));
      expect(count, 1);
    },
  );

  test('registration stops as soon as closing starts', () async {
    final resources = AppResources();
    final closing = resources.close();
    expect(() => resources.own(() {}), throwsStateError);
    await closing;
    expect(() => resources.own(() {}), throwsStateError);
  });
}
