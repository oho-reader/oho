import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart';

void main() {
  test('An earlier development schema is reset on upgrade', () async {
    final directory = await Directory.systemTemp.createTemp(
      'oho_old_database_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/oho.sqlite');
    final old = AppDatabase.withExecutor(NativeDatabase(file));
    try {
      await old.open();
      await old.customStatement('DROP TABLE local_comics');
      await old.customStatement('PRAGMA user_version = 1');
    } finally {
      await old.close();
    }
    final database = AppDatabase.withExecutor(NativeDatabase(file));
    try {
      await database.open();
      expect(await database.select(database.localComics).get(), isEmpty);
      expect(
        (await database.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version'),
        database.schemaVersion,
      );
    } finally {
      await database.close();
    }
  });

  test(
    'Version 10 data is discarded instead of migrating obsolete settings',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'oho_reset_database_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/oho.sqlite');
      final old = AppDatabase.withExecutor(NativeDatabase(file));
      try {
        await old.open();
        await old
            .into(old.favoriteViews)
            .insert(const FavoriteView(key: 'obsolete', data: '{}'));
        await old
            .into(old.sources)
            .insert(
              const SourceRecord(
                id: 'old.source',
                manifestJson: '{}',
                scriptName: 'old.js',
                enabled: true,
                sortOrder: 0,
              ),
            );
        await old.customStatement('PRAGMA user_version = 10');
      } finally {
        await old.close();
      }
      final database = AppDatabase.withExecutor(NativeDatabase(file));
      try {
        await database.open();
        expect(await database.select(database.favoriteViews).get(), isEmpty);
        expect(await database.select(database.sources).get(), isEmpty);
        expect(
          (await database.customSelect('PRAGMA user_version').getSingle())
              .read<int>('user_version'),
          11,
        );
      } finally {
        await database.close();
      }
    },
  );

  test(
    'Business schema opens, closes and reopens persistent SQLite storage',
    () async {
      final directory = await Directory.systemTemp.createTemp('oho_database_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/oho.sqlite');
      final database = AppDatabase.withExecutor(NativeDatabase(file));
      try {
        await database.open();
        expect(
          await database
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_comics'",
              )
              .get(),
          hasLength(1),
        );
        await database.customStatement('PRAGMA application_id = 12345');
      } finally {
        await database.close();
      }
      expect(await file.exists(), isTrue);
      final reopened = AppDatabase.withExecutor(NativeDatabase(file));
      try {
        await reopened.open();
        expect(
          (await reopened.customSelect('PRAGMA application_id').getSingle())
              .read<int>('application_id'),
          12345,
        );
        expect(
          (await reopened.customSelect('PRAGMA user_version').getSingle())
              .read<int>('user_version'),
          reopened.schemaVersion,
        );
      } finally {
        await reopened.close();
      }
    },
  );
}
