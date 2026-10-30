import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/categories/categories.dart';
import 'package:oho/services/explore/explore.dart';
import 'package:oho/models/sources/sources.dart';

import '../../support/category_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CategoryFixture fixture;
  late CategoryService catalog;
  setUp(() async {
    fixture = CategoryFixture();
    await fixture.initialize();
    catalog = CategoryService(
      fixture.sources,
      await CategoryCatalogModel.load(fixture.sources.model),
    );
  });
  tearDown(() async {
    await catalog.saved;
    catalog.dispose();
    await fixture.close();
  });

  test(
    'Groups retain source order and opaque targets reach getList unchanged',
    () async {
      final groups = await catalog.getCategories(catalog.selected!);
      expect(groups.map((group) => group.title), ['推荐', '主题']);
      final entry = groups.first.items.single;
      final page = await catalog.getPage(entry, null);
      expect(page.items.first.sourceId, 'alpha');
      expect(fixture.calls.single.args, {
        'target': {
          'kind': 'ranking',
          'extra': [1, 'two'],
        },
        'cursor': null,
        'filters': {},
      });
      await catalog.getPage(entry, page.nextCursor);
      expect(fixture.calls.last.args['cursor'], 'second');
    },
  );

  test('Selection survives restart; disabled sources and replacements invalidate entries', () async {
    catalog.select('beta');
    await catalog.saved;
    final restored = CategoryService(
      fixture.sources,
      await CategoryCatalogModel.load(fixture.sources.model),
    );
    expect(restored.selected!.id, 'beta');
    restored.dispose();
    final entry = (await catalog.getCategories(catalog.selected!))
        .single
        .items
        .single;
    await fixture.install('beta', ['latest'], replace: true);
    await expectLater(
      catalog.getPage(entry, null),
      throwsA(isA<SourceException>()),
    );
    await fixture.sources.setEnabled('beta', false);
    expect(catalog.selected!.id, 'alpha');
    expect(catalog.entries.map((entry) => entry.id), ['alpha']);
  });

  test(
    'Category order persists independently of Explore in both directions',
    () async {
      final explore = fixture.explore;
      final originalExplore = explore.entries
          .map((entry) => entry.key)
          .toList();
      catalog.select('alpha');
      await catalog.reorder(0, 1);
      expect(catalog.entries.map((entry) => entry.id), ['beta', 'alpha']);
      expect(catalog.selected!.id, 'alpha');
      expect(explore.entries.map((entry) => entry.key), originalExplore);
      await explore.reorder(0, 2);
      expect(catalog.entries.map((entry) => entry.id), ['beta', 'alpha']);
      final reorderedExplore = explore.entries
          .map((entry) => entry.key)
          .toList();
      final restoredCategory = CategoryService(
        fixture.sources,
        await CategoryCatalogModel.load(fixture.sources.model),
      );
      final restoredExplore = ExploreService(
        fixture.sources,
        await ExploreCatalogModel.load(fixture.sources.model),
      );
      try {
        expect(restoredCategory.entries.map((entry) => entry.id), [
          'beta',
          'alpha',
        ]);
        expect(restoredCategory.selected!.id, 'alpha');
        expect(
          restoredExplore.entries.map((entry) => entry.key),
          reorderedExplore,
        );
      } finally {
        await restoredCategory.saved;
        restoredCategory.dispose();
        await restoredExplore.saved;
        restoredExplore.dispose();
      }
    },
  );

  test(
    'Disabled sources retain their slots and new sources are appended',
    () async {
      await fixture.install('gamma', ['latest']);
      await fixture.sources.setEnabled('beta', false);
      await catalog.reorder(0, 1);
      expect(catalog.entries.map((entry) => entry.id), ['gamma', 'alpha']);
      await fixture.sources.setEnabled('beta', true);
      expect(catalog.entries.map((entry) => entry.id), [
        'gamma',
        'beta',
        'alpha',
      ]);
      await fixture.install('delta', ['latest']);
      expect(catalog.entries.map((entry) => entry.id), [
        'gamma',
        'beta',
        'alpha',
        'delta',
      ]);
      await fixture.install('gamma', ['latest'], replace: true);
      expect(catalog.entries.map((entry) => entry.id), [
        'gamma',
        'beta',
        'alpha',
        'delta',
      ]);
      await catalog.saved;
      final restored = CategoryService(
        fixture.sources,
        await CategoryCatalogModel.load(fixture.sources.model),
      );
      expect(restored.entries.map((entry) => entry.id), [
        'gamma',
        'beta',
        'alpha',
        'delta',
      ]);
      await restored.saved;
      restored.dispose();
    },
  );

  test(
    'Sources without a category hook remain visible with an empty directory',
    () async {
      await fixture.install('plain', ['latest']);
      catalog.select('plain');
      expect(await catalog.getCategories(catalog.selected!), isEmpty);
      expect(fixture.categoryCalls, isEmpty);
    },
  );
}
