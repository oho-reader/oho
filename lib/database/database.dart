import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'schema/favorites.dart';
import 'schema/history.dart';
import 'schema/local.dart';

part 'database.g.dart';

/// Shared SQLite connection; schema and repositories live in this directory.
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
  AppDatabase() : super(driftDatabase(name: 'oho'));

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
