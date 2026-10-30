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

  Future<void> settled() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      if (container.read(exploreControllerProvider).selected?.loading ==
          false) {
        return;
      }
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
    'Only selected columns load; switching and backward pagination reuse pages',
    () async {
      expect(fixture.calls, hasLength(1));
      final firstKey = fixture.explore.entries.first.key;
      final otherKey = fixture.explore.entries[1].key;
      await controller.next();
      expect(container.read(exploreControllerProvider).selected!.index, 1);
      controller.select(otherKey);
      await settled();
      expect(fixture.calls, hasLength(3));
      controller.select(firstKey);
      expect(container.read(exploreControllerProvider).selected!.index, 1);
      controller.previous();
      expect(container.read(exploreControllerProvider).selected!.index, 0);
      await controller.next();
      expect(fixture.calls, hasLength(3));
      await controller.refresh();
      expect(container.read(exploreControllerProvider).selected!.index, 0);
      expect(
        container.read(exploreControllerProvider).selected!.pages,
        hasLength(1),
      );
      expect(container.read(exploreControllerProvider).selected!.generation, 1);
      expect(fixture.calls.last.args['cursor'], isNull);
    },
  );

  test(
    'A failed next page retains old items and retries the same opaque cursor',
    () async {
      var failOnce = true;
      fixture.onList = (source, args) {
        if (failOnce) {
          failOnce = false;
          throw StateError('offline');
        }
        return fixture.page(source, args);
      };
      await controller.next();
      final failed = container.read(exploreControllerProvider).selected!;
      expect(failed.index, 0);
      expect(failed.current!.items, isNotEmpty);
      expect(failed.error, contains('offline'));
      await controller.retry();
      expect(container.read(exploreControllerProvider).selected!.index, 1);
      expect(fixture.calls.last.args['cursor'], 'second');
    },
  );

  test('Sorting keeps selection; disabling the selected source falls back to first column', () async {
    final selected = container.read(exploreControllerProvider).selectedKey;
    await fixture.explore.reorder(2, 0);
    expect(container.read(exploreControllerProvider).selectedKey, selected);
    await fixture.sources.setEnabled('alpha', false);
    await settled();
    expect(
      container.read(exploreControllerProvider).entries.single.sourceId,
      'beta',
    );
    await fixture.sources.setEnabled('beta', false);
    await container.pump();
    expect(container.read(exploreControllerProvider).selectedKey, isNull);
    expect(container.read(exploreControllerProvider).entries, isEmpty);
  });

  test(
    'Disabled sources and late responses cannot resurrect removed columns',
    () async {
      final response = Completer<Object?>();
      fixture.onList = (source, args) => response.future;
      final request = controller.next();
      await Future<void>.delayed(Duration.zero);
      await fixture.sources.setEnabled('alpha', false);
      response.complete(
        fixture.page('alpha', {
          'target': {'kind': 'latest'},
          'cursor': 'second',
        }),
      );
      await request;
      await settled();
      expect(
        container
            .read(exploreControllerProvider)
            .entries
            .every((e) => e.sourceId == 'beta'),
        isTrue,
      );
      expect(container.read(exploreControllerProvider).tabs.keys, [
        fixture.explore.entries.single.key,
      ]);
    },
  );

  test('Switching columns preserves a background pagination request', () async {
    final firstKey = fixture.explore.entries.first.key;
    final otherKey = fixture.explore.entries[1].key;
    final response = Completer<Object?>();
    fixture.onList = (source, args) => args['cursor'] == 'second'
        ? response.future
        : fixture.page(source, args);
    final old = controller.next();
    await Future<void>.delayed(Duration.zero);
    controller.select(otherKey);
    await settled();
    response.complete(
      fixture.page('alpha', {
        'target': {'kind': 'latest'},
        'cursor': 'second',
      }),
    );
    await old;
    expect(container.read(exploreControllerProvider).selectedKey, otherKey);
    controller.select(firstKey);
    expect(container.read(exploreControllerProvider).selected!.index, 1);
    expect(fixture.calls, hasLength(3));
  });

  test(
    'Source replacement discards pending results but keeps the selected column',
    () async {
      final selected = container.read(exploreControllerProvider).selectedKey;
      final revision = container
          .read(exploreControllerProvider)
          .entries
          .first
          .revision;
      final response = Completer<Object?>();
      fixture.onList = (_, _) => response.future;
      final old = controller.next();
      await Future<void>.delayed(Duration.zero);
      fixture.onList = null;
      await fixture.install('alpha', ['latest', 'popular'], replace: true);
      await settled();
      response.completeError(StateError('late replaced source failure'));
      await old;
      final view = container.read(exploreControllerProvider);
      expect(view.selectedKey, selected);
      expect(view.entries.first.revision, isNot(revision));
      expect(view.selected!.index, 0);
      expect(view.selected!.error, isNull);
    },
  );

  test('Retry after a timeout rebuilds the runtime without resetting other pages or double fetching', () async {
    var failOnce = true;
    fixture.onList = (source, args) {
      if (failOnce) {
        failOnce = false;
        throw const SourceException('timeout', 'timed out');
      }
      return fixture.page(source, args);
    };
    await controller.next();
    expect(
      container.read(exploreControllerProvider).selected!.error,
      contains('timeout'),
    );
    await controller.retry();
    await settled();
    expect(container.read(exploreControllerProvider).selected!.index, 1);
    expect(fixture.calls, hasLength(3));
  });

  test(
    'A declared single page disables next even if the source returns a cursor',
    () async {
      fixture.onList = (source, args) => {
        ...fixture.page(source, args) as Map,
        'totalPages': 1,
        'nextCursor': 'incorrect-next',
      };
      await controller.refresh();
      final calls = fixture.calls.length;
      await controller.next();
      expect(container.read(exploreControllerProvider).selected!.index, 0);
      expect(fixture.calls, hasLength(calls));
    },
  );

  test(
    'Repeated content with advancing cursors cannot produce duplicate pages',
    () async {
      fixture.onList = (source, args) => {
        ...fixture.page(source, {'target': args['target'], 'cursor': null})
            as Map,
        'totalPages': 5,
        'nextCursor': 'cursor-${fixture.calls.length}',
      };
      await controller.refresh();
      await controller.next();
      final tab = container.read(exploreControllerProvider).selected!;
      expect(tab.index, 0);
      expect(tab.pages, hasLength(1));
      expect(tab.current!.nextCursor, isNull);
      final calls = fixture.calls.length;
      await controller.next();
      expect(fixture.calls, hasLength(calls));
    },
  );

  test('An empty extra page stops on the last nonempty page', () async {
    fixture.onList = (_, _) => {
      'items': [],
      'nextCursor': 'bad-next',
      'totalPages': 5,
    };
    await controller.next();
    final tab = container.read(exploreControllerProvider).selected!;
    expect(tab.index, 0);
    expect(tab.current!.items, isNotEmpty);
    expect(tab.current!.totalPages, 1);
    expect(tab.canNext, isFalse);
  });

  test(
    'A repeated cursor cannot cause an endless loop even with different items',
    () async {
      fixture.onList = (source, args) => {
        ...fixture.page(source, args) as Map,
        'nextCursor': 'second',
        'totalPages': 5,
      };
      await controller.next();
      final tab = container.read(exploreControllerProvider).selected!;
      expect(tab.index, 1);
      expect(tab.canNext, isFalse);
      final calls = fixture.calls.length;
      await controller.next();
      expect(fixture.calls, hasLength(calls));
    },
  );

  test(
    'A discovered last page updates the total on cached earlier pages',
    () async {
      fixture.onList = (source, args) => {
        ...fixture.page(source, args) as Map,
        'totalPages': 5,
      };
      await controller.refresh();
      await controller.next();
      expect(
        container.read(exploreControllerProvider).selected!.current!.totalPages,
        2,
      );
      controller.previous();
      expect(
        container.read(exploreControllerProvider).selected!.current!.totalPages,
        2,
      );
    },
  );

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
        'cursor': 'second',
      }),
    );
    await Future.wait([first, second]);
    expect(container.read(exploreControllerProvider).selected!.index, 1);
  });
}
