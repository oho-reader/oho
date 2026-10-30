import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/repositories/preferences.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/search/search_settings.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../reader/reader_settings_test.dart' show ControlledSettingsStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<SearchSettingsModel> load() async {
    final model = await SearchSettingsModel.load();
    addTearDown(model.dispose);
    return model;
  }

  const comic = ComicSummary(
    sourceId: 'source',
    id: '1',
    title: 'An Adventure',
    tags: [
      ComicTag(kind: 'genre', name: 'Fantasy'),
      ComicTag(kind: 'author', name: 'Alice'),
    ],
  );

  test(
    'Defaults match title, tags and authors by case-insensitive substring',
    () {
      for (final keyword in [' ADVENT ', 'fant', 'ALICE']) {
        final rule = SearchFilterRule(keyword: keyword);
        expect(rule.scope, SearchFilterScope.both);
        expect(rule.match, SearchFilterMatch.contains);
        expect(rule.matches(comic), isTrue);
      }
      expect(() => SearchFilterRule(keyword: '   '), throwsArgumentError);
      expect(SearchFilterRule(keyword: '.*').matches(comic), isFalse);
    },
  );

  test(
    'Every scope supports contains and exact matching on individual fields',
    () {
      for (final scope in SearchFilterScope.values) {
        for (final match in SearchFilterMatch.values) {
          bool matches(String keyword) => SearchFilterRule(
            keyword: keyword,
            scope: scope,
            match: match,
          ).matches(comic);
          expect(matches('an adventure'), scope != SearchFilterScope.tags);
          expect(matches('ALICE'), scope != SearchFilterScope.title);
          expect(matches('fantasy'), scope != SearchFilterScope.title);
          expect(
            matches('advent'),
            match == SearchFilterMatch.contains &&
                scope != SearchFilterScope.tags,
          );
          expect(
            matches('fant'),
            match == SearchFilterMatch.contains &&
                scope != SearchFilterScope.title,
          );
          expect(matches('Fantasy Alice'), isFalse);
        }
      }
      const noTags = ComicSummary(sourceId: 'other', id: '1', title: 'Alice');
      expect(
        SearchFilterRule(
          keyword: 'alice',
          scope: SearchFilterScope.tags,
        ).matches(noTags),
        isFalse,
      );
      expect(SearchFilterRule(keyword: 'alice').matches(noTags), isTrue);
    },
  );

  test(
    'Rules are global, OR-combined and additions, edits, deletions persist',
    () async {
      final settings = await load();
      expect(settings.hides(comic), isFalse);
      await settings.add(SearchFilterRule(keyword: 'unmatched'));
      await settings.add(
        SearchFilterRule(
          keyword: 'alice',
          scope: SearchFilterScope.tags,
          match: SearchFilterMatch.exact,
        ),
      );
      expect(settings.hides(comic), isTrue);
      final restored = await load();
      expect(restored.rules, hasLength(2));
      expect(restored.rules.last.scope, SearchFilterScope.tags);
      expect(restored.rules.last.match, SearchFilterMatch.exact);
      await restored.update(1, SearchFilterRule(keyword: 'unknown'));
      expect(restored.hides(comic), isFalse);
      await restored.remove(0);
      expect((await load()).rules.single.keyword, 'unknown');
    },
  );

  test(
    'Malformed preferences and invalid individual rules are ignored',
    () async {
      for (final raw in [
        'broken',
        '[]',
        '{"rules":false}',
        jsonEncode({
          'rules': [
            null,
            {},
            {'keyword': ' ', 'scope': 'both', 'match': 'contains'},
            {'keyword': 'x', 'scope': 'unknown', 'match': 'exact'},
            SearchFilterRule(keyword: 'valid').toJson(),
          ],
        }),
      ]) {
        await PreferencesRepository().setString(
          SearchSettingsModel.storageKey,
          raw,
        );
        final settings = await load();
        expect(settings.rules.length, raw.contains('valid') ? 1 : 0);
      }
    },
  );

  test(
    'Queued writes preserve latest rules and recover after write failure',
    () async {
      final platform = ControlledSettingsStorage()
        ..firstWrite = Completer<void>();
      SharedPreferencesAsyncPlatform.instance = platform;
      final settings = await load();
      final first = settings.add(SearchFilterRule(keyword: 'first'));
      await Future<void>.delayed(Duration.zero);
      final second = settings.update(0, SearchFilterRule(keyword: 'latest'));
      platform.firstWrite!.complete();
      await Future.wait([first, second]);
      expect((await load()).rules.single.keyword, 'latest');
      platform.failWrites = true;
      await settings.remove(0);
      expect(settings.errorMessage, contains('未能保存'));
      platform.failWrites = false;
      await settings.add(SearchFilterRule(keyword: 'recovered'));
      expect(settings.errorMessage, isNull);
      expect((await load()).rules.single.keyword, 'recovered');
    },
  );
}
