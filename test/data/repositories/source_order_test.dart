import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/preferences/categories.dart';
import 'package:oho/data/repositories/preferences/explore.dart';
import 'package:oho/data/repositories/preferences/search.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/source.dart';

class _Sources extends ChangeNotifier implements SourceRegistry {
  List<String> ids = ['b', 'a', 'c'];

  @override
  List<CategorySource> get categorySources => [
    for (final id in ids) CategorySource(id, id, 'revision'),
  ];

  @override
  List<SearchSource> get searchable => [
    for (final id in ids) SearchSource(id, id, 'revision'),
  ];

  @override
  List<SourceExplore> get explore => [
    for (final id in ids)
      SourceExplore(SourceManifest({'id': id, 'name': id}), {
        'id': 'list',
        'title': id,
      }, 'revision'),
  ];

  @override
  int get filterVersion => 0;
  @override
  Future<void> get filtersSaved async {}
  @override
  Future<void> restoreFilters() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements PreferencesStore {
  final values = <String, Object?>{};
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      (values[key] as List<String>?)?.toList();
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> setStringList(String key, List<String> value) async =>
      values[key] = value.toList();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final kind in ['explore', 'category', 'search']) {
    group('$kind source order', () {
      late _Sources sources;
      late _Preferences store;
      late List<String> Function() entries;
      late Future<void> Function(int, int) reorder;
      late Future<void> Function() saved;
      late ChangeNotifier model;

      String key(String id) =>
          kind == 'explore' ? jsonEncode([id, 'list']) : id;
      List<String> storedOrder() => kind == 'search'
          ? (jsonDecode(
              store.values[SearchPreferences.storageKey] as String,
            ) as Map)['order'].cast<String>()
          : (store.values[kind == 'explore'
                    ? ExplorePreferences.storageKey
                    : CategoryPreferences.orderStorageKey]
                as List<String>);

      setUp(() async {
        sources = _Sources();
        store = _Preferences();
        final order = ['missing', 'c', 'a', 'b'].map(key).toList();
        if (kind == 'search') {
          store.values[SearchPreferences.storageKey] = jsonEncode({
            'order': order,
          });
          final preferences = await SearchPreferences.load(sources, store);
          model = preferences;
          entries = () => preferences.allEntries.map((e) => e.id).toList();
          reorder = preferences.reorder;
          saved = () => preferences.saved;
        } else if (kind == 'category') {
          store.values[CategoryPreferences.orderStorageKey] = order;
          final preferences = await CategoryPreferences.load(sources, store);
          model = preferences;
          entries = () => preferences.allEntries.map((e) => e.id).toList();
          reorder = preferences.reorder;
          saved = () => preferences.saved;
        } else {
          store.values[ExplorePreferences.storageKey] = order;
          final preferences = await ExplorePreferences.load(sources, store);
          model = preferences;
          entries = () =>
              preferences.allEntries.map((e) => e.sourceId).toList();
          reorder = preferences.reorder;
          saved = () => preferences.saved;
        }
        addTearDown(sources.dispose);
        addTearDown(model.dispose);
        await saved();
      });

      test('restores saved order instead of registry order', () {
        expect(entries(), ['c', 'a', 'b']);
      });

      test(
        'moves entries while retaining unavailable source positions',
        () async {
          await reorder(0, 2);
          expect(entries(), ['a', 'b', 'c']);
          expect(storedOrder(), ['missing', 'a', 'b', 'c'].map(key).toList());
          await reorder(2, 0);
          expect(entries(), ['c', 'a', 'b']);
          expect(storedOrder(), ['missing', 'c', 'a', 'b'].map(key).toList());
        },
      );

      test('restores a returning source to its saved position', () async {
        await reorder(0, 2);
        sources.ids = ['c', 'missing', 'b', 'a'];
        sources.notifyListeners();
        await saved();
        expect(entries(), ['missing', 'a', 'b', 'c']);
      });

      test('appends new sources with the feature default order', () async {
        sources.ids = ['z', 'b', 'y', 'a', 'c'];
        sources.notifyListeners();
        await saved();
        final added = kind == 'search' ? ['y', 'z'] : ['z', 'y'];
        expect(entries(), ['c', 'a', 'b', ...added]);
        expect(
          storedOrder(),
          ['missing', 'c', 'a', 'b', ...added].map(key).toList(),
        );
      });
    });
  }
}
