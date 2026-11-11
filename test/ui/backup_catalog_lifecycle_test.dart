import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/backup.dart';
import 'package:oho/data/repositories/preferences/reader.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/services/database/database.dart';
import 'package:oho/data/services/database/sources.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/ui/backup/view_model.dart';
import 'package:oho/ui/categories/view_model.dart';
import 'package:oho/ui/core/comics/filters.dart';
import 'package:oho/ui/explore/view_model.dart';
import 'package:oho/ui/search/view_model.dart';
import 'package:oho/ui/settings/categories.dart';
import 'package:oho/ui/settings/comment_filters.dart';
import 'package:oho/ui/settings/explore.dart';
import 'package:oho/ui/settings/search_sources.dart';
import 'package:oho/ui/settings/search_filters.dart';

class _Preferences implements PreferencesStore {
  Future<void>? loading;
  @override
  Future<String?> getString(String key) async {
    if (key.startsWith('category.') ||
        key.startsWith('explore.') ||
        key == 'search.preferences' ||
        key == 'search.settings') {
      await loading;
    }
    return null;
  }

  @override
  Future<List<String>?> getStringList(String key) async {
    await loading;
    return null;
  }

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async => {};
  @override
  Future<void> replaceAllowed(
    Map<String, Object?> values,
    Set<String> keys,
  ) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ProviderContainer container;
  late _Preferences preferences;

  setUp(() async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    preferences = _Preferences();
    final reader = await ReaderPreferences.load(store: preferences);
    addTearDown(reader.dispose);
    final sources = SourceRepository(
      SourceRegistry(SourcesStore(database)),
      Directory.systemTemp,
      runtimeFactory: (_, _) async => throw StateError('No sources installed'),
    );
    addTearDown(sources.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        preferencesStoreProvider.overrideWithValue(preferences),
        readerPreferencesProvider.overrideWithValue(reader),
        sourceCatalogProvider.overrideWithValue(sources),
      ],
    );
    addTearDown(container.dispose);
    await Future.wait([
      container.read(exploreCatalogProvider.future),
      container.read(categoryCatalogProvider.future),
      container.read(searchCatalogProvider.future),
    ]);
  });

  for (final screen in [
    'explore',
    'category',
    'search',
    'searchEntry',
    'comments',
  ]) {
    test(
      'replacement restore rebuilds active $screen without reusing disposed preferences',
      () async {
        final ProviderListenable<Object?> provider = switch (screen) {
          'explore' => exploreViewModelProvider,
          'category' => categoryViewModelProvider,
          'search' => searchViewModelProvider(''),
          'comments' => commentFilterPreferencesProvider,
          _ => searchEntryViewModelProvider,
        };
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        final backupSubscription = container.listen(
          backupViewModelProvider,
          (_, _) {},
        );
        addTearDown(backupSubscription.close);
        final model = container.read(backupViewModelProvider.notifier);
        final bytes = await model.export(BackupKind.app);
        final backup = await model.inspect(Stream.value(bytes), BackupKind.app);
        final gate = Completer<void>();
        preferences.loading = gate.future;
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });

        expect(await model.restore(backup, replace: true), isNull);
        // Keep replacement resources pending while active consumers rebuild.
        expect(container.read(provider), isNotNull);
        if (screen == 'searchEntry') {
          expect(container.read(searchEntryViewModelProvider).catalog, isNull);
        }
        if (screen == 'comments') {
          expect(
            container.read(commentFilterPreferencesProvider).isLoading,
            isTrue,
          );
        }
        gate.complete();
        await Future.wait([
          container.read(exploreCatalogProvider.future),
          container.read(categoryCatalogProvider.future),
          container.read(searchCatalogProvider.future),
          if (screen == 'comments')
            container.read(commentFilterPreferencesProvider.future),
        ]);
        await container.pump();
        expect(container.read(provider), isNotNull);
      },
    );
  }

  for (final screen in [
    'explore',
    'category',
    'search',
    'filters',
    'comicFilters',
    'comments',
  ]) {
    testWidgets('$screen settings wait for replacement preferences', (
      tester,
    ) async {
      final page = switch (screen) {
        'explore' => const ExploreSettingsPage(),
        'category' => const CategorySettingsPage(),
        'search' => const SearchSourceOrderPage(),
        'filters' => const SearchFilterSettingsPage(),
        'comments' => const CommentFilterSettingsPage(),
        _ => ComicFilterBuilder(builder: (_, _) => const Text('Ready')),
      };
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: page),
        ),
      );
      await tester.pumpAndSettle();
      final gate = Completer<void>();
      preferences.loading = gate.future;
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      switch (screen) {
        case 'explore':
          container.invalidate(exploreCatalogProvider);
        case 'category':
          container.invalidate(categoryCatalogProvider);
        case 'search':
          container.invalidate(searchCatalogProvider);
        case 'comments':
          container.invalidate(commentFilterPreferencesProvider);
        default:
          container.invalidate(searchFilterPreferencesProvider);
      }

      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
