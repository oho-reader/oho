import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/models/categories/categories.dart';
import 'package:oho/models/sources/sources.dart';
import 'package:oho/ui/category/category_list_controller.dart';
import 'package:oho/ui/category/category_list_page.dart';
import 'package:oho/ui/explore/explore_controller.dart';
import 'package:oho/ui/favorites/favorites_controller.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/search/search_controller.dart';
import 'package:oho/ui/search/search_page.dart';

import '../support/ui_source.dart';

Map<String, Object?> categories() => {
  'key': 'category',
  'label': '分类多选',
  'type': 'multiselect',
  'default': ['a'],
  'options': [
    {'value': 'a', 'label': '类别A'},
    {'value': 'b', 'label': '类别B'},
  ],
};

UiSourceRuntime cursorRuntime() {
  final runtime = UiSourceRuntime(home: false);
  runtime.declaration.addAll({
    'pagination': {
      'search': 'cursor',
      'getList': 'cursor',
      'getFavoriteComics': 'cursor',
    },
    'searchFilters': [categories()],
  });
  runtime.handlers['getListFilters'] = (_) => [categories()];
  for (final method in ['search', 'getList', 'getFavoriteComics']) {
    runtime.handlers[method] = (args) => {
      'items': [UiSourceRuntime.comic(args['cursor'] == null ? '首页' : '末页')],
      'nextCursor': args['cursor'] == null ? ' opaque:$method:2 ' : null,
    };
  }
  return runtime;
}

Future<void> settle(ProviderContainer container) async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
    await container.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final shared in [false, true]) {
    test(
      'Catalog/controller cursor chains, shared filters=$shared; favorites retry retains cursor',
      () async {
        final runtime = cursorRuntime();
        if (shared) runtime.declaration['filterScope'] = 'source';
        final h = await UiSourceHarness.create(runtime: runtime);
        addTearDown(h.close);
        final container = ProviderContainer(
          overrides: [
            sourceCatalogProvider.overrideWithValue(h.sources),
            preferencesRepositoryProvider.overrideWithValue(h.preferences),
          ],
        );
        addTearDown(container.dispose);
        final search = (await container.read(searchCatalogProvider.future))!;
        final explore = (await container.read(exploreCatalogProvider.future))!;
        final category = (await container.read(
          categoryCatalogProvider.future,
        ))!;
        expect(search.selected!.pagination, 'cursor');
        expect(explore.entries.single.pagination, 'cursor');
        expect(category.selected!.pagination, 'cursor');
        expect(h.sources.model.favoriteSources.single.pagination, 'cursor');
        final sp = searchControllerProvider('q');
        final ep = exploreControllerProvider;
        final entry = CategoryEntry(category.selected!, 'List', {
          'kind': 'target',
        });
        final cp = categoryListControllerProvider(entry);
        final key = (
          source: 'example.demo',
          revision: h.sources.model.favoriteSources.single.revision,
          folder: 'a',
        );
        final fp = networkFavoriteBrowserProvider(key);
        final subscriptions = [
          container.listen(sp, (_, _) {}),
          container.listen(ep, (_, _) {}),
          container.listen(cp, (_, _) {}),
          container.listen(fp, (_, _) {}),
        ];
        addTearDown(() {
          for (final s in subscriptions) {
            s.close();
          }
        });
        await settle(container);
        expect(container.read(sp).pagination.current!.items.single.id, '首页');
        expect(container.read(ep).selected!.current!.items.single.id, '首页');
        expect(container.read(cp).pagination.current!.items.single.id, '首页');
        expect(container.read(fp).items.single.summary.id, '首页');
        expect(
          runtime.calls
              .where(
                (c) =>
                    ['search', 'getList', 'getFavoriteComics'].contains(c.$1),
              )
              .every(
                (c) => c.$2.containsKey('cursor') && !c.$2.containsKey('page'),
              ),
          isTrue,
        );
        final before = runtime.calls.length;
        await container.read(sp.notifier).jumpTo(99);
        await container.read(ep.notifier).jumpTo(99);
        await container.read(cp.notifier).jumpTo(99);
        await container.read(fp.notifier).jumpTo(99);
        expect(runtime.calls, hasLength(before));
        await container.read(sp.notifier).next();
        await container.read(ep.notifier).next();
        await container.read(cp.notifier).next();
        expect(container.read(sp).pagination.current!.items.single.id, '末页');
        expect(container.read(ep).selected!.canNext, isFalse);
        expect(container.read(cp).pagination.canNext, isFalse);
        var fail = true;
        runtime.handlers['getFavoriteComics'] = (args) {
          if (fail) throw const SourceException('requestFailed', 'temporary');
          return {
            'items': [UiSourceRuntime.comic('末页')],
            'nextCursor': null,
          };
        };
        await container.read(fp.notifier).next();
        expect(container.read(fp).pagination.error, contains('temporary'));
        fail = false;
        await container.read(fp.notifier).retry();
        final requests = runtime.calls
            .where((c) => c.$1 == 'getFavoriteComics')
            .toList();
        expect(requests.map((c) => c.$2['cursor']), [
          null,
          ' opaque:getFavoriteComics:2 ',
          ' opaque:getFavoriteComics:2 ',
        ]);
        expect(container.read(fp).items.single.summary.id, '末页');
        await container.read(fp.notifier).previous();
        expect(container.read(fp).items.single.summary.id, '首页');
        await container.read(fp.notifier).refresh();
        expect(runtime.calls.last.$2['cursor'], isNull);
        expect(container.read(fp).pagination.pages.keys, [0]);
        search.applySelection('example.demo', {'category': []});
        await search.saved;
        expect(search.filtersFor('example.demo'), {'category': []});
        await settle(container);
        if (shared) {
          expect(container.read(cp).filters, {'category': []});
          expect(container.read(ep).filters, {'category': []});
          expect(container.read(cp).pagination.index, 0);
          expect(container.read(ep).selected!.index, 0);
        }
        container.read(cp.notifier).setFilters({
          'category': ['a', 'b'],
        });
        await settle(container);
        expect(
          runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['filters'],
          {
            'category': ['a', 'b'],
          },
        );
        expect(container.read(cp).pagination.index, 0);
        await category.saved;
        expect(
          category.model.filtersFor(
            category.selected!,
            target: {'kind': 'other'},
            groups: [SearchFilter(categories())],
          ),
          {
            'category': shared ? ['a', 'b'] : ['a'],
          },
        );
        if (shared) {
          expect(search.filtersFor('example.demo'), {
            'category': ['a', 'b'],
          });
          expect(container.read(ep).filters, {
            'category': ['a', 'b'],
          });
          expect(
            runtime.calls.lastWhere((c) => c.$1 == 'search').$2['filters'],
            {
              'category': ['a', 'b'],
            },
          );
          expect(
            await h.sources.model.state('example.demo', '__oho.sharedFilters'),
            {
              'category': ['a', 'b'],
            },
          );
          container.read(ep.notifier).setFilters({
            'category': ['b'],
          });
          await settle(container);
          await explore.saved;
          expect(search.filtersFor('example.demo'), {
            'category': ['b'],
          });
          expect(container.read(cp).filters, {
            'category': ['b'],
          });
          final restored = SourcesModel(SourcesRepository(h.database));
          addTearDown(restored.dispose);
          for (final record in h.sources.model.records.values) {
            restored.remember(record);
          }
          restored.describe('example.demo', runtime.description);
          await restored.restoreFilters();
          expect(
            restored.sharedFiltersFor('example.demo', [
              SearchFilter(categories()),
            ]),
            {
              'category': ['b'],
            },
          );
        }
        container.invalidate(searchCatalogProvider);
        final reloaded = (await container.read(searchCatalogProvider.future))!;
        expect(reloaded.filtersFor('example.demo'), {
          'category': shared ? ['b'] : [],
        });
        container.invalidate(categoryCatalogProvider);
        final categoryReloaded = (await container.read(
          categoryCatalogProvider.future,
        ))!;
        expect(
          categoryReloaded.model.filtersFor(
            categoryReloaded.selected!,
            target: {'kind': 'target'},
            groups: [SearchFilter(categories())],
          ),
          {
            'category': shared ? ['b'] : ['a', 'b'],
          },
        );
      },
    );
  }

  testWidgets(
    'Network favorites cursor UI retries the same token, returns cached pages and refreshes to head',
    (tester) async {
      await tester.runAsync(() async {
        final runtime = cursorRuntime();
        var fail = true;
        runtime.handlers['getFavoriteComics'] = (args) {
          if (args['cursor'] != null && fail) {
            throw const SourceException('requestFailed', 'temporary');
          }
          return {
            'items': [
              UiSourceRuntime.comic(args['cursor'] == null ? '首页' : '末页'),
            ],
            'nextCursor': args['cursor'] == null ? 'token' : null,
          };
        };
        final h = await UiSourceHarness.create(runtime: runtime);
        addTearDown(h.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceCatalogProvider.overrideWithValue(h.sources),
              preferencesRepositoryProvider.overrideWithValue(h.preferences),
            ],
            child: const MaterialApp(home: FavoritesPage()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('打开文件夹'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('example.demo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('目标文件夹'));
        await tester.pumpAndSettle();
        expect(find.text('漫画首页'), findsOneWidget);
        expect(find.text('第1页'), findsOneWidget);
        await tester.tap(find.text('下一页'));
        await tester.pumpAndSettle();
        expect(find.textContaining('temporary'), findsOneWidget);
        fail = false;
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(find.text('漫画末页'), findsOneWidget);
        expect(
          runtime.calls
              .where((c) => c.$1 == 'getFavoriteComics')
              .map((c) => c.$2['cursor']),
          [null, 'token', 'token'],
        );
        await tester.tap(find.text('上一页'));
        await tester.pumpAndSettle();
        expect(find.text('漫画首页'), findsOneWidget);
        expect(
          runtime.calls.where((c) => c.$1 == 'getFavoriteComics'),
          hasLength(3),
        );
        await tester.drag(find.byType(ListView).last, const Offset(0, 400));
        await tester.pumpAndSettle();
        expect(
          runtime.calls
              .lastWhere((c) => c.$1 == 'getFavoriteComics')
              .$2['cursor'],
          isNull,
        );
        expect(find.text('第1页'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

  testWidgets(
    'Search multiselect toggles independently and preserves explicit empty selection',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create(runtime: cursorRuntime());
        addTearDown(h.close);
        final container = ProviderContainer(
          overrides: [
            sourceCatalogProvider.overrideWithValue(h.sources),
            preferencesRepositoryProvider.overrideWithValue(h.preferences),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: SearchPage()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('类别B'));
        await tester.pumpAndSettle();
        final catalog = (await container.read(searchCatalogProvider.future))!;
        expect(catalog.filtersFor('example.demo'), {
          'category': ['a', 'b'],
        });
        await tester.tap(find.text('类别A'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('类别B'));
        await tester.pumpAndSettle();
        expect(catalog.filtersFor('example.demo'), {'category': []});
        await catalog.saved;
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

  testWidgets(
    'Category cursor UI has no fictional total or jump dialog, filter sheet applies empty multi selection',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create(runtime: cursorRuntime());
        addTearDown(h.close);
        final container = ProviderContainer(
          overrides: [
            sourceCatalogProvider.overrideWithValue(h.sources),
            preferencesRepositoryProvider.overrideWithValue(h.preferences),
          ],
        );
        addTearDown(container.dispose);
        final catalog = (await container.read(categoryCatalogProvider.future))!;
        final entry = CategoryEntry(catalog.selected!, 'Cursor list', {
          'kind': 'test',
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(home: CategoryListPage(entry: entry)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('第1页'), findsOneWidget);
        await tester.tap(find.text('第1页'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byType(TextFormField), findsNothing);
        await tester.tap(find.text('下一页'));
        await tester.pumpAndSettle();
        expect(find.text('漫画末页'), findsOneWidget);
        expect(find.text('第2页'), findsOneWidget);
        await tester.tap(find.text('上一页'));
        await tester.pumpAndSettle();
        expect(find.text('漫画首页'), findsOneWidget);
        await tester.tap(find.byTooltip('筛选与排序'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('类别A'));
        await tester.tap(find.text('应用'));
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['filters'],
          {'category': []},
        );
        await tester.tap(find.byTooltip('刷新'));
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['cursor'],
          isNull,
        );
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['filters'],
          {'category': []},
        );
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
}
