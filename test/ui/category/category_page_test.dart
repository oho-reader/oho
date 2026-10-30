import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/services/categories/categories.dart';
import 'package:oho/ui/category/category_list_page.dart';
import 'package:oho/ui/category/category_page.dart';
import 'package:oho/ui/category/category_settings_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/shared/comic_list.dart';

import '../../support/category_fixture.dart';

void main() {
  late CategoryFixture fixture;
  late CategoryService catalog;
  var closed = false;
  setUp(() async {
    closed = false;
    fixture = CategoryFixture();
    fixture.listFilters.add({
      'key': 'sort',
      'label': '排序',
      'type': 'dropdown',
      'default': 'new',
      'options': [
        {'value': 'new', 'label': '最新'},
        {'value': 'popular', 'label': '热门'},
      ],
    });
    await fixture.initialize();
    catalog = CategoryService(
      fixture.sources,
      await CategoryCatalogModel.load(fixture.sources.model),
    );
  });
  Future<void> close() async {
    if (closed) return;
    await catalog.saved;
    catalog.dispose();
    await fixture.close();
    closed = true;
  }

  tearDown(close);

  void testCategory(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        final closing = close();
        for (var i = 0; i < 100 && !closed; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(closed, isTrue);
        await closing;
      }
    });
  }

  Widget app() => ProviderScope(
    overrides: [
      sourceCatalogProvider.overrideWithValue(fixture.sources),
      categoryCatalogProvider.overrideWith((ref) async => catalog),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (context) => CategoryPage(
          onOpenSettings: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const CategorySettingsPage()),
          ),
        ),
      ),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  testCategory('Category definitions have no manual refresh controls', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byTooltip('刷新'), findsNothing);
    expect(find.byType(RefreshIndicator), findsNothing);
    final calls = fixture.categoryCalls.length;
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await settle(tester);
    expect(fixture.categoryCalls.length, calls);
    expect(find.text('排行'), findsOneWidget);
  });

  testCategory(
    'Source tabs show grouped entries and open a paginated list and details',
    (tester) async {
      await tester.pumpWidget(app());
      await settle(tester);
      expect(find.text('推荐'), findsOneWidget);
      expect(find.text('主题'), findsOneWidget);
      expect(find.text('排行'), findsOneWidget);
      expect(find.text('爱情'), findsNothing);
      await tester.tap(find.text('beta'));
      await settle(tester);
      expect(find.text('爱情'), findsOneWidget);
      expect(find.text('排行'), findsNothing);
      await tester.tap(find.text('alpha'));
      await settle(tester);
      await tester.tap(find.text('排行'));
      await settle(tester);
      expect(find.byType(CategoryListPage), findsOneWidget);
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.text('alpha ranking first 0'), findsOneWidget);
      await tester.tap(find.text('下一页'));
      await settle(tester);
      expect(find.text('alpha ranking second 0'), findsOneWidget);
      await tester.tap(find.text('上一页'));
      await settle(tester);
      await tester.tap(find.text('alpha ranking first 0'));
      await settle(tester);
      expect(find.byType(ComicDetailPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testCategory(
    'Category list filters persist separately from Explore and reset to page one',
    (tester) async {
      await tester.pumpWidget(app());
      await settle(tester);
      await tester.tap(find.text('排行'));
      await settle(tester);
      await tester.tap(find.text('下一页'));
      await settle(tester);
      final calls = fixture.calls.length;
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '热门'));
      await tester.pump();
      expect(fixture.calls.length, calls);
      await tester.tap(find.text('应用'));
      await settle(tester);
      expect(fixture.calls.length, calls + 1);
      expect(fixture.calls.last.args['page'], 1);
      expect(fixture.calls.last.args['filters'], {'sort': 'popular'});
      expect(find.text('第1/2页'), findsOneWidget);
      expect(fixture.explore.model.filtersFor(fixture.explore.entries.first), {
        'sort': 'new',
      });
      await tester.tap(find.text('下一页'));
      await settle(tester);
      expect(fixture.calls.last.args['filters'], {'sort': 'popular'});
      await tester.runAsync(() => catalog.saved);
      final reloaded = await tester.runAsync(
        () => CategoryCatalogModel.load(fixture.sources.model),
      );
      expect(reloaded!.filtersFor(reloaded.entries.first), {'sort': 'popular'});
      reloaded.dispose();
      expect(tester.takeException(), isNull);
    },
  );

  testCategory('Page label opens a validated direct-jump dialog', (
    tester,
  ) async {
    fixture.onList = (source, args) => {
      ...fixture.page(source, args) as Map,
      'totalPages': 50,
    };
    await tester.pumpWidget(app());
    await settle(tester);
    await tester.tap(find.text('排行'));
    await settle(tester);
    final calls = fixture.calls.length;
    await tester.tap(find.text('第1/50页'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '51');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('无效的页码'), findsOneWidget);
    expect(fixture.calls, hasLength(calls));
    await tester.enterText(find.byType(TextFormField), '40');
    await tester.tap(find.text('确认'));
    await settle(tester);
    expect(find.text('第40/50页'), findsOneWidget);
    expect(fixture.calls, hasLength(calls + 1));
    expect(fixture.calls.last.args['page'], 40);
  });

  testCategory(
    'Category settings reorder tabs without changing selection or Explore',
    (tester) async {
      await tester.pumpWidget(app());
      await settle(tester);
      final exploreOrder = fixture.explore.entries
          .map((entry) => entry.key)
          .toList();
      await tester.tap(find.byTooltip('设置'));
      await settle(tester);
      expect(find.byType(CategorySettingsPage), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      final handle = find.descendant(
        of: find.widgetWithText(ListTile, 'beta'),
        matching: find.byIcon(Icons.drag_handle),
      );
      expect(handle, findsOneWidget);
      expect(
        tester.getCenter(handle).dx,
        lessThan(tester.getCenter(find.text('beta')).dx),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(find.byIcon(Icons.drag_handle).first),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await settle(tester);
      expect(catalog.entries.map((entry) => entry.id), ['beta', 'alpha']);
      expect(catalog.selected!.id, 'alpha');
      expect(fixture.explore.entries.map((entry) => entry.key), exploreOrder);
      await tester.pageBack();
      await settle(tester);
      expect(tester.widgetList<Tab>(find.byType(Tab)).map((tab) => tab.text), [
        'beta',
        'alpha',
      ]);
      expect(find.text('排行'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testCategory('Empty sources, missing categories and retry are visible', (
    tester,
  ) async {
    fixture.onCategories = (_) => throw StateError('offline');
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.textContaining('offline'), findsOneWidget);
    fixture.onCategories = null;
    await tester.tap(find.text('重试'));
    await settle(tester);
    expect(find.text('排行'), findsOneWidget);
    final installing = fixture.install('plain', ['latest']);
    await settle(tester);
    await installing;
    await tester.tap(find.text('plain'));
    await settle(tester);
    expect(find.text('此漫画源暂无分类'), findsOneWidget);
    for (final source in [...fixture.sources.installed]) {
      final disabling = fixture.sources.setEnabled(source.manifest.id, false);
      await settle(tester);
      await disabling;
    }
    expect(find.text('暂无已启用的漫画源'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testCategory('Pull to refresh works for a short comic list', (tester) async {
    fixture.itemCount = 1;
    await tester.pumpWidget(app());
    await settle(tester);
    await tester.tap(find.text('排行'));
    await settle(tester);
    final before = fixture.calls.length;
    await tester.drag(find.byType(ComicList), const Offset(0, 400));
    await settle(tester);
    expect(fixture.calls.length, before + 1);
    expect(fixture.calls.last.args['page'], 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
