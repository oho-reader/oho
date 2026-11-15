import '../helpers/password_backup.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/tags/dictionary.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/backup/backup_view_model.dart';

class _Preferences implements PreferencesStore {
  final values = <String, Object?>{};
  Future<void>? writing;
  bool failBoolReads = false;

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async => {
    for (final entry in values.entries)
      if (allowList == null || allowList.contains(entry.key))
        entry.key: entry.value,
  };

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<List<String>?> getStringList(String key) async =>
      (values[key] as List?)?.cast<String>().toList();

  @override
  Future<bool?> getBool(String key) async {
    if (failBoolReads) throw StateError('Settings storage unavailable');
    return values[key] as bool?;
  }

  @override
  Future<void> setString(String key, String value) async {
    await writing;
    values[key] = value;
  }

  @override
  Future<void> setStringList(String key, List<String> value) async {
    await writing;
    values[key] = List.of(value);
  }

  @override
  Future<void> setBool(String key, bool value) async {
    await writing;
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<void> replaceAllowed(
    Map<String, Object?> replacement,
    Set<String> keys,
  ) async {
    values.removeWhere((key, _) => keys.contains(key));
    values.addAll(replacement);
  }
}

void main() {
  late ProviderContainer container;
  late _Preferences preferences;
  late PasswordBackup model;

  setUp(() async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    preferences = _Preferences();
    preferences.values['tagTranslation.enabled'] = false;
    final translation = TagTranslationRepository(
      preferences: preferences,
      cache: TranslationCache(Directory.systemTemp),
      downloader: TranslationDownloader(GithubTranslationTransport()),
    );
    addTearDown(translation.close);
    final reader = await ReaderPreferences.load(store: preferences);
    addTearDown(reader.dispose);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        preferencesStoreProvider.overrideWithValue(preferences),
        readerPreferencesProvider.overrideWithValue(reader),
        tagTranslationProvider.overrideWithValue(translation),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(backupViewModelProvider, (_, _) {});
    addTearDown(subscription.close);
    model = PasswordBackup(container.read(backupViewModelProvider.notifier));
  });

  test(
    'export waits for pending settings without starting unused catalogs',
    () async {
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      preferences.writing = gate.future;
      final save = container
          .read(themePreferencesProvider)
          .setMode(ThemeAppearance.dark);
      var completed = false;
      final export = model.export(BackupKind.app).then((bytes) {
        completed = true;
        return bytes;
      });
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);
      gate.complete();
      await save;
      final archive = BackupArchive.decode(await export);
      final settings = archive['preferences'] as Map;
      expect(jsonDecode(settings['theme.settings'] as String), {
        'mode': 'dark',
        'palette': 'pink',
      });
      expect(container.exists(searchRepositoryProvider), isFalse);
      expect(container.exists(categoryRepositoryProvider), isFalse);
      expect(container.exists(exploreRepositoryProvider), isFalse);
      expect(container.exists(searchFilterPreferencesProvider), isFalse);
      expect(container.exists(commentFilterPreferencesProvider), isFalse);
    },
  );

  test(
    'replacement waits for pending saves before restoring live settings',
    () async {
      final theme = container.read(themePreferencesProvider);
      await theme.setMode(ThemeAppearance.dark);
      final backup = await model.inspect(
        Stream.value(await model.export(BackupKind.app)),
        BackupKind.app,
      );
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      preferences.writing = gate.future;
      final save = theme.setMode(ThemeAppearance.light);
      var completed = false;
      final restore = model.restore(backup, replace: true).then((warning) {
        completed = true;
        return warning;
      });
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);
      gate.complete();
      await save;
      expect(await restore, isNull);
      expect(container.read(themePreferencesProvider), same(theme));
      expect(theme.mode, ThemeAppearance.dark);
    },
  );

  test('refresh failure warns after restoring data and still replaces lazy settings', () async {
    final theme = container.read(themePreferencesProvider);
    await theme.setMode(ThemeAppearance.dark);
    final backup = await model.inspect(
      Stream.value(await model.export(BackupKind.app)),
      BackupKind.app,
    );
    await theme.setMode(ThemeAppearance.light);
    final filters = await container.read(
      searchFilterPreferencesProvider.future,
    );
    preferences.failBoolReads = true;

    final warning = await model.restore(backup, replace: true);

    expect(warning, contains('数据已恢复，但部分状态刷新失败，请重启应用'));
    expect(warning, contains('Settings storage unavailable'));
    expect(theme.mode, ThemeAppearance.dark);
    expect(
      await container.read(searchFilterPreferencesProvider.future),
      isNot(same(filters)),
    );
  });

  test('app export includes comment keywords', () async {
    final comments = await container.read(
      commentFilterPreferencesProvider.future,
    );
    await comments.add('spoiler');

    final archive = BackupArchive.decode(await model.export(BackupKind.app));

    expect((archive['preferences'] as Map)['comments.keywords'], ['spoiler']);
    final favorites = BackupArchive.decode(
      await model.export(BackupKind.favorites),
    );
    expect(favorites['preferences'], isEmpty);
  });

  test(
    'export drains an existing comment save before taking the snapshot',
    () async {
      final comments = await container.read(
        commentFilterPreferencesProvider.future,
      );
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      preferences.writing = gate.future;
      final save = comments.add('spoiler');
      final export = model.export(BackupKind.app);

      await expectLater(
        export.timeout(const Duration(milliseconds: 100)),
        throwsA(isA<TimeoutException>()),
      );
      gate.complete();
      await save;
      final archive = BackupArchive.decode(await export);
      expect((archive['preferences'] as Map)['comments.keywords'], ['spoiler']);
    },
  );

  test('replacement refreshes active comment filters even when another refresh fails', () async {
    final subscription = container.listen(
      commentFilterPreferencesProvider,
      (_, _) {},
    );
    addTearDown(subscription.close);
    final comments = await container.read(
      commentFilterPreferencesProvider.future,
    );
    await comments.add('spoiler');
    final backup = await model.inspect(
      Stream.value(await model.export(BackupKind.app)),
      BackupKind.app,
    );
    await comments.remove(0);
    await comments.add('advertisement');
    preferences.failBoolReads = true;

    expect(await model.restore(backup, replace: true), isNotNull);

    final restored = await container.read(
      commentFilterPreferencesProvider.future,
    );
    expect(restored.keywords, ['spoiler']);
    expect(restored.hides('SPOILER ahead'), isTrue);
    expect(restored.hides('advertisement'), isFalse);
  });

  test(
    'all current portable settings round-trip without runtime probe state',
    () async {
      const portable = <String, Object?>{
        'theme.settings': '{"mode":"dark","palette":"pink"}',
        'home.settings': '{}',
        'comic_cards.settings': '{"showFavoriteBadge":false}',
        'reader.settings': '{}',
        'search.settings': '{"rules":[]}',
        'search.preferences': '{"history":["manga"]}',
        'comments.keywords': ['spoiler', '广告'],
        'explore.order': ['example'],
        'explore.disabled': ['disabled'],
        'explore.filters': '{}',
        'category.source': 'example',
        'category.order': ['example'],
        'category.disabled': ['disabled'],
        'category.filters': '{}',
        'downloads.wifiOnly': true,
        'downloads.concurrency': '3',
        'tagTranslation.enabled': false,
      };
      preferences.values.addAll({
        ...portable,
        'tagTranslation.lastAttempt': '2026-01-01T00:00:00Z',
        'tagTranslation.lastWifiProbe': '2026-01-02T00:00:00Z',
      });
      final bytes = await model.export(BackupKind.app);
      expect(BackupArchive.decode(bytes)['preferences'], portable);
      final backup = await model.inspect(Stream.value(bytes), BackupKind.app);
      preferences.values
        ..clear()
        ..addAll({
          'tagTranslation.lastAttempt': '2026-02-01T00:00:00Z',
          'tagTranslation.lastWifiProbe': '2026-02-02T00:00:00Z',
        });

      expect(await model.restore(backup, replace: true), isNull);

      expect(
        BackupArchive.decode(await model.export(BackupKind.app))['preferences'],
        portable,
      );
      expect(
        await preferences.getString('tagTranslation.lastAttempt'),
        '2026-02-01T00:00:00Z',
      );
      expect(
        await preferences.getString('tagTranslation.lastWifiProbe'),
        '2026-02-02T00:00:00Z',
      );
    },
  );

  for (final invalid in <Object?>[
    'not a list',
    true,
    ['spoiler', 42],
    List.filled(10001, 'keyword'),
  ]) {
    test(
      'inspection rejects invalid comment keyword lists (${invalid.runtimeType})',
      () async {
        final archive = BackupArchive.decode(
          await model.export(BackupKind.app),
        );
        archive['preferences'] = {'comments.keywords': invalid};
        await expectLater(
          model.inspect(
            Stream.value(BackupArchive.encode(archive)),
            BackupKind.app,
          ),
          throwsA(isA<FormatException>()),
        );
      },
    );
  }

  test('inspection rejects unclassified preference keys', () async {
    final archive = BackupArchive.decode(await model.export(BackupKind.app));
    archive['preferences'] = {'unknown.setting': true};
    await expectLater(
      model.inspect(
        Stream.value(BackupArchive.encode(archive)),
        BackupKind.app,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('replacement clears comment filters absent from the backup', () async {
    final backup = await model.inspect(
      Stream.value(await model.export(BackupKind.app)),
      BackupKind.app,
    );
    final comments = await container.read(
      commentFilterPreferencesProvider.future,
    );
    await comments.add('spoiler');

    expect(await model.restore(backup, replace: true), isNull);

    final restored = await container.read(
      commentFilterPreferencesProvider.future,
    );
    expect(restored.keywords, isEmpty);
  });

  for (final scenario in [
    (kind: BackupKind.app, replace: false),
    (kind: BackupKind.favorites, replace: false),
    (kind: BackupKind.favorites, replace: true),
  ]) {
    test(
      '${scenario.kind.name} restore (replace: ${scenario.replace}) leaves settings unchanged',
      () async {
        final theme = container.read(themePreferencesProvider);
        await theme.setMode(ThemeAppearance.dark);
        final backup = await model.inspect(
          Stream.value(await model.export(scenario.kind)),
          scenario.kind,
        );
        await theme.setMode(ThemeAppearance.light);
        final filters = await container.read(
          searchFilterPreferencesProvider.future,
        );
        final comments = await container.read(
          commentFilterPreferencesProvider.future,
        );
        await comments.add('local keyword');
        preferences.failBoolReads = true;

        expect(await model.restore(backup, replace: scenario.replace), isNull);

        expect(theme.mode, ThemeAppearance.light);
        expect(
          (await container.read(commentFilterPreferencesProvider.future))
              .keywords,
          ['local keyword'],
        );
        expect(
          await container.read(searchFilterPreferencesProvider.future),
          same(filters),
        );
        final exported = BackupArchive.decode(
          await model.export(BackupKind.app),
        );
        expect(
          jsonDecode(
            (exported['preferences'] as Map)['theme.settings'] as String,
          )['mode'],
          'light',
        );
      },
    );
  }
}
