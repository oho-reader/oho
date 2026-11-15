import '../helpers/password_backup.dart';

import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/ui/backup/backup_view_model.dart';
import 'package:oho/ui/local/local_view_model.dart';

class _MemoryPreferences implements PreferencesStore {
  final _values = <String, Object?>{};

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async => {
    for (final entry in _values.entries)
      if (allowList == null || allowList.contains(entry.key))
        entry.key: entry.value,
  };

  @override
  Future<void> setString(String key, String value) async =>
      _values[key] = value;

  @override
  Future<void> replaceAllowed(
    Map<String, Object?> values,
    Set<String> keys,
  ) async {
    _values.removeWhere((key, _) => keys.contains(key));
    _values.addAll(values);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('local export can resolve the selected comics', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final subscription = container.listen(localViewModelProvider, (_, _) {});
    addTearDown(subscription.close);

    final items = await container
        .read(localViewModelProvider.notifier)
        .exportSelection({});

    expect(items, isEmpty);
    expect(container.read(localViewModelProvider), isNull);
  });

  for (final replace in [false, true]) {
    test(
      'app backup includes color and restores it only on replacement ($replace)',
      () async {
        final database = AppDatabase.withExecutor(NativeDatabase.memory());
        addTearDown(database.close);
        final preferences = _MemoryPreferences();
        final reader = await ReaderPreferences.load(store: preferences);
        addTearDown(reader.dispose);
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            preferencesStoreProvider.overrideWithValue(preferences),
            readerPreferencesProvider.overrideWithValue(reader),
          ],
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          backupViewModelProvider,
          (_, _) {},
        );
        addTearDown(subscription.close);
        final viewModel = PasswordBackup(
          container.read(backupViewModelProvider.notifier),
        );
        final theme = container.read(themePreferencesProvider);
        await theme.setPalette(ThemePalette.blue);

        final bytes = await viewModel.export(BackupKind.app);
        final data = BackupArchive.decode(bytes);
        final savedTheme = jsonDecode(
          (data['preferences'] as Map)['theme.settings'] as String,
        ) as Map;
        expect(savedTheme['palette'], 'blue');
        await theme.setPalette(ThemePalette.green);
        final backup = await viewModel.inspect(
          Stream.value(bytes),
          BackupKind.app,
        );
        final warning = await viewModel.restore(backup, replace: replace);

        expect(warning, isNull);
        expect(theme.palette, replace ? ThemePalette.blue : ThemePalette.green);
        final persisted = await preferences.getAll();
        expect(
          (jsonDecode(persisted['theme.settings'] as String) as Map)['palette'],
          replace ? 'blue' : 'green',
        );
      },
    );
  }

  for (final kind in BackupKind.values) {
    for (final replace in [false, true]) {
      test('${kind.name} restore completes (replace: $replace)', () async {
        final database = AppDatabase.withExecutor(NativeDatabase.memory());
        addTearDown(database.close);
        final preferences = _MemoryPreferences();
        final reader = await ReaderPreferences.load(store: preferences);
        addTearDown(reader.dispose);
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            preferencesStoreProvider.overrideWithValue(preferences),
            readerPreferencesProvider.overrideWithValue(reader),
          ],
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          backupViewModelProvider,
          (_, _) {},
        );
        addTearDown(subscription.close);
        final viewModel = PasswordBackup(
          container.read(backupViewModelProvider.notifier),
        );
        final bytes = await viewModel.export(kind);
        final backup = await viewModel.inspect(Stream.value(bytes), kind);

        final warning = await viewModel.restore(backup, replace: replace);

        expect(warning, isNull);
        expect(container.read(backupViewModelProvider), isNull);
      });
    }

    test('${kind.name} export produces an inspectable backup', () async {
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final preferences = _MemoryPreferences();
      final reader = await ReaderPreferences.load(store: preferences);
      addTearDown(reader.dispose);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(database),
          preferencesStoreProvider.overrideWithValue(preferences),
          readerPreferencesProvider.overrideWithValue(reader),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(backupViewModelProvider, (_, _) {});
      addTearDown(subscription.close);
      final viewModel = PasswordBackup(
        container.read(backupViewModelProvider.notifier),
      );

      final bytes = await viewModel.export(kind);
      final backup = await viewModel.inspect(Stream.value(bytes), kind);

      expect(backup.kind, kind);
      expect(backup.comics, 0);
      expect(container.read(backupViewModelProvider), isNull);
    });
  }
}
