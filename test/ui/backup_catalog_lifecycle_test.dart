import '../helpers/password_backup.dart';

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/ui/backup/backup_view_model.dart';
import 'package:oho/ui/categories/categories_view_model.dart';
import 'package:oho/ui/core/comics/comic_filters.dart';
import 'package:oho/ui/explore/explore_view_model.dart';
import 'package:oho/ui/search/search_view_model.dart';
import 'package:oho/ui/settings/category_settings_page.dart';
import 'package:oho/ui/settings/comment_filter_settings_page.dart';
import 'package:oho/ui/settings/explore_settings_page.dart';
import 'package:oho/ui/settings/search_source_order_page.dart';
import 'package:oho/ui/settings/search_filter_settings_page.dart';

import '../helpers/memory_preferences.dart';

class _Preferences {
  _Preferences() : store = MemoryPreferences() {
    store.backend.onOperation = (op, key) async {
      if (op == 'get' &&
          (key.startsWith('category.') ||
              key.startsWith('explore.') ||
              key == 'search.preferences' ||
              key == 'search.settings' ||
              key == 'comments.keywords')) {
        await loading;
      }
    };
  }

  final MemoryPreferences store;
  Future<void>? loading;
}

void main() {
  late ProviderContainer container;
  late _Preferences preferences;

  setUp(() async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    preferences = _Preferences();
    final reader = await ReaderPreferences.load(store: preferences.store);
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
        preferencesStoreProvider.overrideWithValue(preferences.store),
        readerPreferencesProvider.overrideWithValue(reader),
        sourceRepositoryProvider.overrideWithValue(sources),
      ],
    );
    addTearDown(container.dispose);
    await Future.wait([
      container.read(exploreRepositoryProvider.future),
      container.read(categoryRepositoryProvider.future),
      container.read(searchRepositoryProvider.future),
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
        final model = PasswordBackup(
          container.read(backupViewModelProvider.notifier),
        );
        final bytes = await model.export(BackupKind.app);
        final backup = await model.inspect(Stream.value(bytes), BackupKind.app);
        final gate = Completer<void>();
        preferences.loading = gate.future;
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });

        final restore = model.restore(backup, replace: true);
        await Future<void>.delayed(Duration.zero);
        // Active consumers stay alive while in-place reload awaits storage.
        expect(container.read(provider), isNotNull);
        gate.complete();
        expect(await restore, isNull);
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
          container.invalidate(exploreRepositoryProvider);
        case 'category':
          container.invalidate(categoryRepositoryProvider);
        case 'search':
          container.invalidate(searchRepositoryProvider);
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
