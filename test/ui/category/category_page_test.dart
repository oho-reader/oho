import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/categories.dart';
import 'package:oho/ui/category/category_controller.dart';
import 'package:oho/ui/category/category_list_page.dart';
import 'package:oho/ui/category/category_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/shared/comic_list.dart';

import '../../support/category_fixture.dart';

void main() {
  late CategoryFixture fixture;
  late CategoryCatalog catalog;
  var closed = false;
  setUp(() async {
    closed = false;
    fixture = CategoryFixture();
    await fixture.initialize();
    catalog = await CategoryCatalog.load(fixture.sources);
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
    child: const MaterialApp(home: CategoryPage()),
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
    expect(find.text('此书源暂无分类'), findsOneWidget);
    for (final source in [...fixture.sources.installed]) {
      final disabling = fixture.sources.setEnabled(source.manifest.id, false);
      await settle(tester);
      await disabling;
    }
    expect(find.text('暂无已启用的书源，请先导入并启用书源'), findsOneWidget);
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
    expect(fixture.calls.last.args['cursor'], isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
