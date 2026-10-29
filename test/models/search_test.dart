import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/search.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/explore_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ExploreFixture fixture;
  late SearchCatalog catalog;
  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
    catalog = await SearchCatalog.load(fixture.sources);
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
      final loaded = await SearchCatalog.load(fixture.sources);
      expect(loaded.selected!.id, 'beta');
      expect(loaded.history, catalog.history);
      loaded.removeHistory('query 20');
      expect(loaded.history, isNot(contains('query 20')));
      loaded.clearHistory();
      await loaded.saved;
      loaded.dispose();
      final empty = await SearchCatalog.load(fixture.sources);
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

  test('Corrupted preferences do not prevent searching', () async {
    await SharedPreferencesAsync().setString(SearchCatalog.storageKey, '{bad');
    final loaded = await SearchCatalog.load(fixture.sources);
    expect(loaded.history, isEmpty);
    expect(loaded.selected!.id, 'alpha');
    loaded.dispose();
  });
}
