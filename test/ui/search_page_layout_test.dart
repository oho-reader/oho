import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/preferences/search_preferences.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/ui/search/search_page.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/data/stores/preferences_store.dart';

class _MemoryPreferences implements PreferencesStore {
  final _values = <String, String>{};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async =>
      _values[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpPage(WidgetTester tester) async {
  final database = AppDatabase.withExecutor(NativeDatabase.memory());
  addTearDown(database.close);
  final registry = SourceRegistry(SourcesStore(database));
  addTearDown(registry.dispose);
  final store = _MemoryPreferences();
  await store.setString(
    SearchPreferences.storageKey,
    '{"history":["Previous query"]}',
  );
  final preferences = await SearchPreferences.load(registry, store);
  final sources = SourceRepository(
    registry,
    Directory.systemTemp,
    runtimeFactory: (_, _) async =>
        throw StateError('No source runtime needed'),
  );
  final catalog = SearchRepository(sources, preferences);
  addTearDown(catalog.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        searchRepositoryProvider.overrideWith((ref) async => catalog),
        sourceRegistryProvider.overrideWithValue(registry),
      ],
      child: MaterialApp(
        theme: buildAppTheme(ColorScheme.fromSeed(seedColor: Colors.pink)),
        home: const SearchPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('history entries retain their long-press menu', (tester) async {
    await _pumpPage(tester);
    await tester.longPress(find.text('Previous query'));
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('Previous query'), findsNothing);
  });

  testWidgets('clear history still asks for confirmation', (tester) async {
    await _pumpPage(tester);
    await tester.tap(find.byTooltip('清空全部'));
    await tester.pumpAndSettle();
    expect(find.text('清空搜索历史？'), findsOneWidget);
    expect(find.text('Previous query'), findsOneWidget);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('Previous query'), findsNothing);
  });

  testWidgets('history text aligns with headings without decorative icons', (
    tester,
  ) async {
    await _pumpPage(tester);
    final heading = find.text('搜索历史');
    final query = find.text('Previous query');
    expect(tester.getTopLeft(query).dx, tester.getTopLeft(heading).dx);
    expect(find.byIcon(Icons.history), findsNothing);
    expect(find.byType(VerticalDivider), findsNothing);
    expect(
      tester.getTopLeft(query).dy - tester.getBottomLeft(heading).dy,
      lessThanOrEqualTo(28),
    );
    expect(
      tester.getSize(find.byType(ListTile)).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('search page labels the source choices above search history', (
    tester,
  ) async {
    await _pumpPage(tester);
    expect(find.text('漫画源'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('漫画源')).dx,
      tester.getTopLeft(find.text('搜索历史')).dx,
    );
    expect(
      tester.getBottomLeft(find.text('漫画源')).dy,
      lessThan(tester.getTopLeft(find.text('搜索历史')).dy),
    );
    expect(
      tester.widget<Text>(find.text('漫画源')).style,
      tester.widget<Text>(find.text('搜索历史')).style,
    );
  });
}
