import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../library/favorites/tables.dart';
import '../library/history/tables.dart';
import '../local/storage/tables.dart';

part 'app_database.g.dart';

/// Shared connection; business modules own their tables and database operations.
@DriftDatabase(
  tables: [
    LocalComics,
    ReadingHistory,
    FavoriteLists,
    FavoriteComics,
    FavoriteMemberships,
    FavoriteSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase()
    : super(
        driftDatabase(
          name: 'oho',
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
            onResult: (result) {
              if (result.chosenImplementation ==
                  WasmStorageImplementation.inMemory) {
                unawaited(result.resolvedExecutor.close());
                throw StateError('浏览器无法提供数据库持久化存储');
              }
            },
          ),
        ),
      );

  AppDatabase.withExecutor(super.executor);

  @override
  int get schemaVersion => 4;

  // Development policy: reset old schemas instead of maintaining migrations.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      for (final entity in allSchemaEntities.toList().reversed) {
        await migrator.drop(entity);
      }
      await migrator.createAll();
    },
  );

  /// Forces the lazy connection open, surfacing startup failures immediately.
  Future<void> open() async {
    await customSelect('SELECT 1').get();
  }
}
