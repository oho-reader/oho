import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:oho/data/services/database/tables.dart';

part 'database.g.dart';

/// Shared SQLite connection; schema and stores live in this directory.
@DriftDatabase(
  tables: [
    ComicSnapshots,
    SourceDisplays,
    LocalComics,
    ReadingHistory,
    ReadLaterComics,
    FavoriteLists,
    FavoriteComics,
    FavoriteMemberships,
    FavoriteSettings,
    FavoriteViews,
    Sources,
    SourceSettings,
    SourceState,
    DownloadTasks,
    DownloadedChapters,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'oho'));

  AppDatabase.withExecutor(super.executor);

  @override
  int get schemaVersion => 16;

  // Shared content is additive: never reset relationship or progress tables.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      await migrator.createTable(comicSnapshots);
      await migrator.createTable(sourceDisplays);
    },
  );

  /// Forces the lazy connection open, surfacing startup failures immediately.
  Future<void> open() async {
    await customSelect('SELECT 1').get();
  }
}
