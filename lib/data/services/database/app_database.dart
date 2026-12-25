import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:oho/data/services/database/tables.dart';

part 'app_database.g.dart';

/// Shared SQLite connection. Stores own queries and map generated records.
@DriftDatabase(
  tables: [
    FollowingComics,
    ImageFavorites,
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
    SourceRepositories,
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
  int get schemaVersion => 20;

  // Shared content is additive: never reset relationship or progress tables.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await _createIndexes();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 18) await migrator.createTable(followingComics);
      if (from < 17) await migrator.createTable(imageFavorites);
      await migrator.createTable(comicSnapshots);
      await migrator.createTable(sourceDisplays);
      if (from < 19) await _createIndexes();
      if (from < 20) {
        final columns = await customSelect('PRAGMA table_info(sources)').get();
        final hasRepositoryUrl = columns.any(
          (row) => row.read<String>('name') == 'repository_url',
        );
        if (!hasRepositoryUrl) {
          await migrator.addColumn(sources, sources.repositoryUrl);
        }
        await migrator.createTable(sourceRepositories);
      }
    },
  );

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_fav_memberships_comic '
      'ON favorite_memberships (source, comic_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_reading_history_last_read '
      'ON reading_history (last_read_at_micros DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_favorite_comics_added_at '
      'ON favorite_comics (added_at DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_read_later_added_at '
      'ON read_later_comics (added_at_micros DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_image_favorites_added_at '
      'ON image_favorites (added_at DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_local_comics_imported_at '
      'ON local_comics (imported_at DESC)',
    );
  }

  /// Forces the lazy connection open, surfacing startup failures immediately.
  Future<void> open() async {
    await customSelect('SELECT 1').get();
  }
}
