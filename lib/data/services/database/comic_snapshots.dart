import 'package:drift/drift.dart';
import 'package:oho/data/services/database/database.dart';

/// Updates existing snapshots only, preserving membership, order and progress.
class ComicSnapshotsStore {
  ComicSnapshotsStore(this._database);
  final AppDatabase _database;

  Future<void> replace({
    required String source,
    required String id,
    required String title,
    required String? coverUrl,
    required String json,
  }) => _database.transaction(() async {
    await (_database.update(
      _database.readingHistory,
    )..where((t) => t.source.equals(source) & t.comicId.equals(id))).write(
      ReadingHistoryCompanion(
        comicTitle: Value(title),
        coverUrl: Value(coverUrl),
        summaryJson: Value(json),
      ),
    );
    await (_database.update(
      _database.readLaterComics,
    )..where((t) => t.source.equals(source) & t.comicId.equals(id))).write(
      ReadLaterComicsCompanion(
        title: Value(title),
        coverUrl: Value(coverUrl),
        summaryJson: Value(json),
      ),
    );
    await (_database.update(
      _database.favoriteComics,
    )..where((t) => t.source.equals(source) & t.comicId.equals(id))).write(
      FavoriteComicsCompanion(title: Value(title), metadata: Value(json)),
    );
  });
}
