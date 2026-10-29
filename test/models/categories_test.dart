import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/categories.dart';
import 'package:oho/models/sources.dart';

import '../support/category_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CategoryFixture fixture;
  late CategoryCatalog catalog;
  setUp(() async {
    fixture = CategoryFixture();
    await fixture.initialize();
    catalog = await CategoryCatalog.load(fixture.sources);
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
    final restored = await CategoryCatalog.load(fixture.sources);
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
    'Sources without a category hook remain visible with an empty directory',
    () async {
      await fixture.install('plain', ['latest']);
      catalog.select('plain');
      expect(await catalog.getCategories(catalog.selected!), isEmpty);
      expect(fixture.categoryCalls, isEmpty);
    },
  );
}
