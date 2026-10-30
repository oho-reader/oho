import 'package:oho/app/providers.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/sources/sources.dart';
import 'package:oho/ui/explore/explore_controller.dart';

import '../../support/explore_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ExploreFixture fixture;
  late ProviderContainer container;
  late ExploreController controller;
  ExploreViewState view() => container.read(exploreControllerProvider);

  Future<void> settled() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      if (view().selected?.loading == false) return;
    }
    fail('Explore request did not settle');
  }

  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
    container = ProviderContainer(
      overrides: [
        exploreCatalogProvider.overrideWith((ref) async => fixture.explore),
      ],
    );
    container.listen(exploreControllerProvider, (_, _) {});
    await container.read(exploreCatalogProvider.future);
    await container.pump();
    controller = container.read(exploreControllerProvider.notifier);
    await settled();
  });
  tearDown(() async {
    container.dispose();
    await fixture.close();
  });

  test(
    'Only selected columns load; switching and cached navigation reuse pages',
    () async {
      expect(fixture.calls, hasLength(1));
      final firstKey = fixture.explore.entries.first.key;
      final otherKey = fixture.explore.entries[1].key;
      await controller.next();
      controller.select(otherKey);
      await settled();
      expect(fixture.calls, hasLength(3));
      controller.select(firstKey);
      expect(view().selected!.index, 1);
      await controller.previous();
      expect(view().selected!.index, 0);
      await controller.next();
      expect(fixture.calls, hasLength(3));
      await controller.refresh();
      expect(view().selected!.index, 0);
      expect(view().selected!.pages, hasLength(1));
      expect(view().selected!.generation, 1);
      expect(fixture.calls.last.args['page'], 1);
    },
  );

  test('Uncached jump makes exactly one request for the target page', () async {
    fixture.onList = (source, args) => {
      ...fixture.page(source, args) as Map,
      'totalPages': 50,
    };
    await controller.refresh();
    final count = fixture.calls.length;
    await controller.jumpTo(40);
    expect(view().selected!.index, 39);
    expect(fixture.calls, hasLength(count + 1));
    expect(fixture.calls.last.args['page'], 40);
    await controller.previous();
    expect(fixture.calls.last.args['page'], 39);
  });

  test(
    'Failed jump stays on target, hides old content and retries the same page',
    () async {
      fixture.onList = (_, _) => throw StateError('offline');
      await controller.jumpTo(2);
      expect(view().selected!.index, 1);
      expect(view().selected!.current, isNull);
      expect(view().selected!.error, contains('offline'));
      fixture.onList = null;
      await controller.retry();
      expect(view().selected!.index, 1);
      expect(fixture.calls.last.args['page'], 2);
    },
  );

  test(
    'Sorting keeps selection; disabling selected source falls back',
    () async {
      final selected = view().selectedKey;
      await fixture.explore.reorder(2, 0);
      expect(view().selectedKey, selected);
      await fixture.sources.setEnabled('alpha', false);
      await settled();
      expect(view().entries.single.sourceId, 'beta');
      await fixture.sources.setEnabled('beta', false);
      await container.pump();
      expect(view().selectedKey, isNull);
      expect(view().entries, isEmpty);
    },
  );

  test(
    'Disabled source late responses cannot resurrect removed columns',
    () async {
      final response = Completer<Object?>();
      fixture.onList = (_, _) => response.future;
      final request = controller.next();
      await Future<void>.delayed(Duration.zero);
      fixture.onList = null;
      await fixture.sources.setEnabled('alpha', false);
      response.complete(
        fixture.page('alpha', {
          'target': {'kind': 'latest'},
          'page': 2,
        }),
      );
      await request;
      await settled();
      expect(view().entries.every((entry) => entry.sourceId == 'beta'), isTrue);
      expect(view().tabs.keys, [fixture.explore.entries.single.key]);
    },
  );

  test('Switching columns preserves a background page request', () async {
    final firstKey = fixture.explore.entries.first.key;
    final otherKey = fixture.explore.entries[1].key;
    final response = Completer<Object?>();
    fixture.onList = (source, args) =>
        args['page'] == 2 ? response.future : fixture.page(source, args);
    final request = controller.next();
    await Future<void>.delayed(Duration.zero);
    controller.select(otherKey);
    await settled();
    response.complete(
      fixture.page('alpha', {
        'target': {'kind': 'latest'},
        'page': 2,
      }),
    );
    await request;
    expect(view().selectedKey, otherKey);
    controller.select(firstKey);
    expect(view().selected!.index, 1);
    expect(fixture.calls, hasLength(3));
  });

  test(
    'Source replacement discards pending results but keeps selected column',
    () async {
      final selected = view().selectedKey;
      final revision = view().entries.first.revision;
      final response = Completer<Object?>();
      fixture.onList = (_, _) => response.future;
      final request = controller.next();
      await Future<void>.delayed(Duration.zero);
      fixture.onList = null;
      await fixture.install('alpha', ['latest', 'popular'], replace: true);
      await settled();
      response.completeError(StateError('late replaced source failure'));
      await request;
      expect(view().selectedKey, selected);
      expect(view().entries.first.revision, isNot(revision));
      expect(view().selected!.index, 0);
      expect(view().selected!.error, isNull);
    },
  );

  test('Timeout retry rebuilds runtime without double fetching', () async {
    var failOnce = true;
    fixture.onList = (source, args) {
      if (failOnce) {
        failOnce = false;
        throw const SourceException('timeout', 'timed out');
      }
      return fixture.page(source, args);
    };
    await controller.next();
    expect(view().selected!.error, contains('timeout'));
    await controller.retry();
    await settled();
    expect(view().selected!.index, 1);
    expect(fixture.calls, hasLength(3));
  });

  test('Explicit single-page total disables next', () async {
    fixture.onList = (source, args) => {
      ...fixture.page(source, args) as Map,
      'totalPages': 1,
    };
    await controller.refresh();
    final count = fixture.calls.length;
    await controller.next();
    expect(view().selected!.index, 0);
    expect(fixture.calls, hasLength(count));
  });

  test(
    'Empty unknown-total page stays on target and allows another jump',
    () async {
      fixture.onList = (_, _) => {'items': []};
      await controller.refresh();
      await controller.jumpTo(20);
      expect(view().selected!.index, 19);
      expect(view().selected!.current!.items, isEmpty);
      expect(view().selected!.totalPages, isNull);
      expect(view().selected!.canNext, isTrue);
    },
  );

  test('Reactivation retries only an unchanged preexisting error', () async {
    controller.setActive(false);
    fixture.onList = (_, _) => throw StateError('jump failed');
    await controller.jumpTo(2);
    final count = fixture.calls.length;
    controller.setActive(true);
    await container.pump();
    await settled();
    expect(fixture.calls, hasLength(count));
    expect(view().selected!.error, contains('jump failed'));
    controller.setActive(false);
    fixture.onList = null;
    controller.setActive(true);
    await container.pump();
    await settled();
    expect(fixture.calls, hasLength(count + 1));
    expect(view().selected!.error, isNull);
  });

  test('Concurrent next calls issue only one request', () async {
    final response = Completer<Object?>();
    fixture.onList = (_, _) => response.future;
    final first = controller.next();
    final second = controller.next();
    await Future<void>.delayed(Duration.zero);
    expect(fixture.calls, hasLength(2));
    response.complete(
      fixture.page('alpha', {
        'target': {'kind': 'latest'},
        'page': 2,
      }),
    );
    await Future.wait([first, second]);
    expect(view().selected!.index, 1);
  });
}
