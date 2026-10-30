import 'package:oho/app/providers.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/comics/pagination.dart';
import 'package:oho/services/search/search.dart';
import 'package:oho/models/sources/sources.dart';
import 'package:oho/ui/search/search_controller.dart';

import '../../support/explore_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ExploreFixture fixture;
  late SearchService catalog;
  late ProviderContainer container;
  late SearchController controller;
  final provider = searchControllerProvider('comic');
  SearchState search() => container.read(provider);
  ComicPaginationState view() => search().pagination;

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
    catalog = SearchService(
      fixture.sources,
      await SearchCatalogModel.load(fixture.sources.model),
    );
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

  test('Pagination commands reach the selected source; queries restart from page one', () async {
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
    expect(search().query, 'new');
    expect(view().index, 0);
    expect(catalog.history.first, 'new');
    controller.search(' ');
    expect(search().query, 'new');
  });

  test('Rebuilding search disposes the old pending pagination', () async {
    final response = Completer<Object?>();
    fixture.onSearch = (_, _) => response.future;
    final old = controller.next();
    await Future<void>.delayed(Duration.zero);
    fixture.onSearch = null;
    container.invalidate(provider);
    await settled();
    response.completeError(StateError('late disposed search failure'));
    await old;
    expect(view().index, 0);
    expect(view().pages, hasLength(1));
    expect(view().error, isNull);
    controller = container.read(provider.notifier);
  });

  test(
    'Search captures filters for pagination, retry, refresh and edited queries',
    () async {
      fixture.searchFilters['alpha'] = [
        {
          'key': 'field',
          'label': '搜索选项',
          'type': 'dropdown',
          'default': 'all',
          'options': [
            {'value': 'all', 'label': '全部'},
            {'value': 'title', 'label': '名称'},
          ],
        },
      ];
      await fixture.install('alpha', ['latest'], replace: true);
      await settled();
      catalog.setFilter('field', 'title');
      controller.search('filtered');
      await settled();
      expect(fixture.searchCalls.last.args['filters'], {'field': 'title'});
      catalog.setFilter('field', 'all');
      await controller.next();
      expect(fixture.searchCalls.last.args['filters'], {'field': 'title'});
      await controller.refresh();
      expect(fixture.searchCalls.last.args['filters'], {'field': 'title'});
      var failOnce = true;
      fixture.onSearch = (source, args) {
        if (failOnce) {
          failOnce = false;
          throw StateError('offline');
        }
        return fixture.page(source, {
          ...args,
          'target': {'kind': args['query']},
        });
      };
      await controller.next();
      await controller.retry();
      expect(fixture.searchCalls.last.args['filters'], {'field': 'title'});
      controller.search('edited');
      await settled();
      expect(fixture.searchCalls.last.args['filters'], {'field': 'all'});
    },
  );

  test('Confirmed same-source conditions restart exactly once and persist the new filter', () async {
    fixture.searchFilters['alpha'] = [
      {
        'key': 'field',
        'label': '搜索选项',
        'type': 'dropdown',
        'default': 'all',
        'options': [
          {'value': 'all', 'label': '全部'},
          {'value': 'title', 'label': '名称'},
        ],
      },
    ];
    await fixture.install('alpha', ['latest'], replace: true);
    await settled();
    await controller.next();
    final calls = fixture.searchCalls.length;
    controller.search(
      ' edited ',
      sourceId: 'alpha',
      filters: {'field': 'title'},
    );
    await settled();
    expect(fixture.searchCalls.length, calls + 1);
    expect(fixture.searchCalls.last.args, {
      'query': 'edited',
      'page': 1,
      'filters': {'field': 'title'},
    });
    expect(view().index, 0);
    expect(catalog.filtersFor('alpha'), {'field': 'title'});
    controller.search(' ', sourceId: 'beta', filters: {});
    controller.search('ignored', sourceId: 'removed', filters: {});
    await settled();
    expect(fixture.searchCalls.length, calls + 1);
    expect(search().query, 'edited');
    expect(catalog.selected!.id, 'alpha');
    await catalog.saved;
    final loaded = await SearchCatalogModel.load(fixture.sources.model);
    expect(loaded.filtersFor('alpha'), {'field': 'title'});
    loaded.dispose();
  });

  test('Source switching uses submitted query and resets pagination', () async {
    await controller.next();
    catalog.select('beta');
    await settled();
    expect(search().sourceId, 'beta');
    expect(view().index, 0);
    expect(fixture.searchCalls.last.args['query'], 'comic');
    expect(fixture.searchCalls.last.args['page'], 1);
    expect(view().current!.items.first.title, 'beta comic first 0');
  });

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
        'page': 2,
      }),
    );
    await old;
    expect(search().query, 'new');
    expect(view().current!.items.first.title, 'alpha new first 0');
  });

  test(
    'Source disable and replacement invalidate outstanding results',
    () async {
      final response = Completer<Object?>();
      fixture.onSearch = (_, _) => response.future;
      final old = controller.next();
      await Future<void>.delayed(Duration.zero);
      fixture.onSearch = null;
      await fixture.sources.setEnabled('alpha', false);
      await settled();
      response.completeError(StateError('late old source failure'));
      await old;
      expect(search().sourceId, 'beta');
      expect(view().error, isNull);
      final revision = search().revision;
      await fixture.install('beta', ['latest'], replace: true);
      await settled();
      expect(search().revision, isNot(revision));
      await fixture.sources.setEnabled('beta', false);
      await settled();
      expect(search().sourceId, isNull);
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
      expect(fixture.searchCalls.last.args['page'], 2);
    },
  );

  test(
    'Search jumps directly to an uncached page and preserves the source total',
    () async {
      fixture.onSearch = (_, _) => {
        'items': [
          {'id': 'new', 'title': 'New comic'},
        ],
        'totalPages': 50,
      };
      await controller.refresh();
      final calls = fixture.searchCalls.length;
      await controller.jumpTo(40);
      expect(view().index, 39);
      expect(view().canNext, isTrue);
      expect(fixture.searchCalls, hasLength(calls + 1));
      expect(fixture.searchCalls.last.args['page'], 40);
      await controller.previous();
      expect(view().totalPages, 50);
      expect(fixture.searchCalls.last.args['page'], 39);
    },
  );
}
