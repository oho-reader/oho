import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/preferences/search_filters.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/search.dart';

import '../../helpers/memory_preferences.dart';

void main() {
  test(
    'reorders rules durably without changing their matching behavior',
    () async {
      final store = MemoryPreferences();
      final settings = SearchFilterPreferences(store: store);
      addTearDown(settings.dispose);
      await settings.add(
        SearchFilterRule(keyword: 'One', scope: SearchFilterScope.title),
      );
      await settings.add(
        SearchFilterRule(keyword: 'Two', match: SearchFilterMatch.exact),
      );
      await settings.add(SearchFilterRule(keyword: 'Three'));
      await settings.reorder(0, 2);
      expect(settings.rules.map((rule) => rule.keyword), [
        'Two',
        'Three',
        'One',
      ]);
      await settings.reorder(2, 0);
      final restored = await SearchFilterPreferences.load(store);
      addTearDown(restored.dispose);
      expect(restored.rules.map((rule) => rule.keyword), [
        'One',
        'Two',
        'Three',
      ]);
      expect(restored.rules.first.scope, SearchFilterScope.title);
      expect(restored.rules[1].match, SearchFilterMatch.exact);
      expect(
        restored.hides(
          const ComicSummary(sourceId: 's', id: '1', title: 'ONE comic'),
        ),
        isTrue,
      );
      expect(
        restored.hides(
          const ComicSummary(sourceId: 's', id: '2', title: 'Normal'),
        ),
        isFalse,
      );
    },
  );
}
