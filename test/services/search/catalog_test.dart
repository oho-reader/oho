import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/sources/sources.dart';
import 'package:oho/services/search/search.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/explore_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ExploreFixture fixture;
  late SearchService catalog;
  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
    catalog = SearchService(
      fixture.sources,
      await SearchCatalogModel.load(fixture.sources.model),
    );
  });
  tearDown(() async {
    await catalog.saved;
    catalog.dispose();
    await fixture.close();
  });

  test(
    'Keyword-only history deduplicates, caps at 50, and persists selection',
    () async {
      for (var i = 0; i < 55; i++) {
        catalog.record('query $i');
      }
      catalog.select('beta');
      catalog.record(' query 20 ');
      catalog.record('  ');
      expect(catalog.history, hasLength(50));
      expect(catalog.history.first, 'query 20');
      expect(catalog.history.where((q) => q == 'query 20'), hasLength(1));
      expect(catalog.history, isNot(contains('query 0')));
      await catalog.saved;
      final loaded = SearchService(
        fixture.sources,
        await SearchCatalogModel.load(fixture.sources.model),
      );
      expect(loaded.selected!.id, 'beta');
      expect(loaded.history, catalog.history);
      loaded.removeHistory('query 20');
      expect(loaded.history, isNot(contains('query 20')));
      loaded.clearHistory();
      await loaded.saved;
      loaded.dispose();
      final empty = SearchService(
        fixture.sources,
        await SearchCatalogModel.load(fixture.sources.model),
      );
      expect(empty.history, isEmpty);
      empty.dispose();
    },
  );

  test(
    'Only enabled searchable sources appear; selection falls back safely',
    () async {
      fixture.nonSearchable.add('alpha');
      await fixture.install('alpha', ['latest'], replace: true);
      expect(catalog.entries.map((s) => s.id), ['beta']);
      expect(catalog.selected!.id, 'beta');
      await fixture.sources.setEnabled('beta', false);
      expect(catalog.entries, isEmpty);
      expect(catalog.selected, isNull);
      catalog.record('ignored');
      expect(catalog.history, isEmpty);
      await fixture.sources.setEnabled('beta', true);
      expect(catalog.selected!.id, 'beta');
    },
  );

  test(
    'Search passes keyword, opaque cursor and empty filters to source',
    () async {
      final first = await catalog.getPage('alpha', 'comic', null);
      expect(fixture.searchCalls.single.args, {
        'query': 'comic',
        'cursor': null,
        'filters': <String, Object?>{},
      });
      expect(first.items.first.sourceId, 'alpha');
      expect(first.items.first.authors, ['Author 0']);
      final last = await catalog.getPage('alpha', 'comic', first.nextCursor);
      expect(fixture.searchCalls.last.args['cursor'], 'second');
      expect(last.nextCursor, isNull);
      expect(last.totalPages, 2);
    },
  );

  for (final change in ['replacement', 'disable']) {
    test(
      'Search rejects a result when source $change invalidates its revision during the request',
      () async {
        final started = Completer<void>();
        final response = Completer<Object?>();
        fixture.onSearch = (_, _) {
          started.complete();
          return response.future;
        };
        final pending = catalog.getPage('alpha', 'comic', null);
        await started.future;
        if (change == 'replacement') {
          await fixture.install('alpha', ['latest', 'popular'], replace: true);
        } else {
          await fixture.sources.setEnabled('alpha', false);
        }
        final rejected = expectLater(
          pending,
          throwsA(
            isA<SourceException>().having((e) => e.code, 'code', 'notFound'),
          ),
        );
        response.complete(
          fixture.page('alpha', {
            ...fixture.searchCalls.single.args,
            'target': {'kind': 'comic'},
          }),
        );
        await rejected;
      },
    );
  }

  test('Search rejects sources absent from current searchable entries before calling them', () async {
    fixture.nonSearchable.add('alpha');
    await fixture.install('alpha', ['latest'], replace: true);
    await expectLater(
      catalog.getPage('alpha', 'comic', null),
      throwsA(isA<SourceException>().having((e) => e.code, 'code', 'notFound')),
    );
    expect(fixture.searchCalls, isEmpty);
  });

  test('Source-defined filters use defaults, persist per source and discard stale values', () async {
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
      {
        'key': 'order',
        'label': 'order',
        'type': 'dropdown',
        'options': [
          {'value': 'asc', 'label': '升序'},
        ],
      },
    ];
    await fixture.install('alpha', ['latest'], replace: true);
    expect(catalog.filtersFor('alpha'), {'field': 'all'});
    catalog.setFilter('field', 'title');
    catalog.setFilter('order', 'invalid');
    catalog.setFilter('unknown', 'value');
    catalog.select('beta');
    expect(catalog.filtersFor('beta'), isEmpty);
    catalog.select('alpha');
    expect(catalog.filtersFor('alpha'), {'field': 'title'});
    await catalog.saved;
    final loaded = SearchService(
      fixture.sources,
      await SearchCatalogModel.load(fixture.sources.model),
    );
    expect(loaded.filtersFor('alpha'), {'field': 'title'});
    loaded.dispose();
    await catalog.getPage('alpha', 'comic', null);
    expect(fixture.searchCalls.last.args['filters'], {'field': 'title'});
    fixture.searchFilters['alpha']![0] = {
      'key': 'field',
      'label': '搜索选项',
      'type': 'dropdown',
      'default': 'all',
      'options': [
        {'value': 'all', 'label': '全部'},
      ],
    };
    await fixture.install('alpha', ['latest'], replace: true);
    expect(catalog.filtersFor('alpha'), {'field': 'all'});
    fixture.searchFilters['alpha'] = [];
    await fixture.install('alpha', ['latest'], replace: true);
    expect(catalog.filtersFor('alpha'), isEmpty);
  });

  test('Independent search order persists across source changes and temporarily hidden sources', () async {
    await fixture.sources.reorder(['beta', 'alpha']);
    expect(fixture.sources.installed.map((s) => s.manifest.id), [
      'beta',
      'alpha',
    ]);
    expect(catalog.entries.map((s) => s.id), ['alpha', 'beta']);
    await catalog.reorder(0, 1);
    expect(catalog.entries.map((s) => s.id), ['beta', 'alpha']);
    expect(catalog.selected!.id, 'alpha');
    await fixture.sources.reorder(['alpha', 'beta']);
    expect(catalog.entries.map((s) => s.id), ['beta', 'alpha']);
    final loaded = await SearchCatalogModel.load(fixture.sources.model);
    expect(loaded.entries.map((s) => s.id), ['beta', 'alpha']);
    loaded.dispose();
    final rows = await fixture.sources.model.list();
    expect(rows.singleWhere((s) => s.id == 'beta').sortOrder, 1);
    expect(rows.singleWhere((s) => s.id == 'alpha').sortOrder, 0);
    await fixture.install('beta', ['latest'], replace: true);
    expect(catalog.entries.map((s) => s.id), ['beta', 'alpha']);
    await fixture.sources.setEnabled('beta', false);
    expect(catalog.entries.map((s) => s.id), ['alpha']);
    await fixture.sources.setEnabled('beta', true);
    expect(catalog.entries.map((s) => s.id), ['beta', 'alpha']);
    await expectLater(
      fixture.sources.reorder(['alpha', 'alpha']),
      throwsA(isA<SourceException>()),
    );
  });

  test('Initial search order ignores source manager order; newly added sources append', () async {
    await fixture.sources.reorder(['beta', 'alpha']);
    await SharedPreferencesAsync().setString(SearchService.storageKey, '{}');
    final loaded = await SearchCatalogModel.load(fixture.sources.model);
    expect(loaded.entries.map((source) => source.id), ['alpha', 'beta']);
    await loaded.reorder(0, 1);
    await fixture.install('aardvark', ['latest']);
    expect(loaded.entries.map((source) => source.id), [
      'beta',
      'alpha',
      'aardvark',
    ]);
    await fixture.sources.setEnabled('beta', false);
    await loaded.reorder(0, 1);
    await fixture.sources.setEnabled('beta', true);
    expect(loaded.entries.map((source) => source.id), [
      'beta',
      'aardvark',
      'alpha',
    ]);
    await loaded.saved;
    loaded.dispose();
  });

  test('Corrupted preferences do not prevent searching', () async {
    await SharedPreferencesAsync().setString(SearchService.storageKey, '{bad');
    final loaded = SearchService(
      fixture.sources,
      await SearchCatalogModel.load(fixture.sources.model),
    );
    expect(loaded.history, isEmpty);
    expect(loaded.selected!.id, 'alpha');
    loaded.dispose();
  });
}
