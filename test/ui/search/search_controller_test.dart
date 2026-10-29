import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/search.dart';
import 'package:oho/models/sources.dart';
import 'package:oho/ui/search/search_controller.dart';

import '../../support/explore_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ExploreFixture fixture;
  late SearchCatalog catalog;
  late ProviderContainer container;
  late SearchController controller;
  final provider = searchControllerProvider('comic');
  SearchState view() => container.read(provider);

  Future<void> settled() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      if (!view().loading) return;
    }
    fail('Search did not settle');
  }

  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
    catalog = await SearchCatalog.load(fixture.sources);
    container = ProviderContainer(
      overrides: [searchCatalogProvider.overrideWith((ref) async => catalog)],
    );
    container.listen(provider, (_, _) {});
    await container.read(searchCatalogProvider.future);
    await container.pump();
    controller = container.read(provider.notifier);
    await settled();
  });
  tearDown(() async {
    container.dispose();
    await catalog.saved;
    catalog.dispose();
    await fixture.close();
  });

  test('Pagination caches backward pages; refresh and queries restart from page one', () async {
    expect(fixture.searchCalls, hasLength(1));
    expect(view().current!.items.first.title, 'alpha comic first 0');
    await controller.next();
    expect(view().index, 1);
    controller.previous();
    await controller.next();
    expect(fixture.searchCalls, hasLength(2));
    await controller.refresh();
    expect(view().index, 0);
    expect(view().pages, hasLength(1));
    controller.search(' new ');
    await settled();
    expect(view().query, 'new');
    expect(view().index, 0);
    expect(catalog.history.first, 'new');
    controller.search(' ');
    expect(view().query, 'new');
  });

  test('Source switching uses submitted query and resets pagination', () async {
    await controller.next();
    catalog.select('beta');
    await settled();
    expect(view().sourceId, 'beta');
    expect(view().index, 0);
    expect(fixture.searchCalls.last.args['query'], 'comic');
    expect(fixture.searchCalls.last.args['cursor'], isNull);
    expect(view().current!.items.first.title, 'beta comic first 0');
  });

  test(
    'Failure preserves current page and retry uses the same cursor',
    () async {
      fixture.onSearch = (_, _) => throw StateError('offline');
      await controller.next();
      expect(view().error, contains('offline'));
      expect(view().index, 0);
      expect(view().current!.items, isNotEmpty);
      fixture.onSearch = null;
      await controller.retry();
      expect(view().index, 1);
      expect(fixture.searchCalls.last.args['cursor'], 'second');
    },
  );

  test('A late old-query response cannot replace a newer search', () async {
    final response = Completer<Object?>();
    fixture.onSearch = (_, _) => response.future;
    final old = controller.next();
    await Future<void>.delayed(Duration.zero);
    fixture.onSearch = null;
    controller.search('new');
    await settled();
    response.complete(
      fixture.page('alpha', {
        'target': {'kind': 'comic'},
        'cursor': 'second',
      }),
    );
    await old;
    expect(view().query, 'new');
    expect(view().current!.items.first.title, 'alpha new first 0');
  });

  test(
    'Source disable and replacement invalidate outstanding results',
    () async {
      await fixture.sources.setEnabled('alpha', false);
      await settled();
      expect(view().sourceId, 'beta');
      final revision = view().revision;
      await fixture.install('beta', ['latest'], replace: true);
      await settled();
      expect(view().revision, isNot(revision));
      await fixture.sources.setEnabled('beta', false);
      await settled();
      expect(view().sourceId, isNull);
      expect(view().pages, isEmpty);
    },
  );

  test(
    'Timeout retry rebuilds the runtime without duplicate fetching',
    () async {
      var failOnce = true;
      fixture.onSearch = (source, args) {
        if (failOnce) {
          failOnce = false;
          throw const SourceException('timeout', 'timeout');
        }
        return fixture.page(source, {
          ...args,
          'target': {'kind': args['query']},
        });
      };
      await controller.next();
      expect(view().error, contains('timeout'));
      final calls = fixture.searchCalls.length;
      await controller.retry();
      expect(view().index, 1);
      expect(fixture.searchCalls, hasLength(calls + 1));
    },
  );

  test(
    'Empty or duplicate pages end pagination without replacing prior items',
    () async {
      fixture.onSearch = (source, args) => {
        'items': [
          {'id': 'first-0', 'title': 'duplicate'},
        ],
        'nextCursor': 'third',
      };
      await controller.next();
      expect(view().index, 0);
      expect(view().canNext, isFalse);
      expect(view().current!.items.first.title, 'alpha comic first 0');
      fixture.onSearch = (_, _) => {'items': [], 'nextCursor': null};
      controller.search('empty');
      await settled();
      expect(view().current!.items, isEmpty);
      expect(view().canNext, isFalse);
    },
  );
}
