import 'package:drift/drift.dart';
import 'package:oho/data/services/database/database.dart';

/// Queue and published chapters share the app connection. Publishing is atomic.
class DownloadsStore {
  DownloadsStore(this._db);
  final AppDatabase _db;

  Future<List<DownloadTaskRecord>> tasks() => (_db.select(
    _db.downloadTasks,
  )..orderBy([(t) => OrderingTerm.asc(t.rowId)])).get();
  Future<List<DownloadedChapterRecord>> chapters() =>
      _db.select(_db.downloadedChapters).get();

  Future<void> saveTask(DownloadTaskRecord task) =>
      _db.into(_db.downloadTasks).insertOnConflictUpdate(task);

  Future<void> publish(DownloadedChapterRecord chapter) =>
      _db.transaction(() async {
        await _db.into(_db.downloadedChapters).insert(chapter);
        await removeTask(chapter.id);
      });

  Future<void> removeTask(String id) async {
    await (_db.delete(_db.downloadTasks)..where((t) => t.id.equals(id))).go();
  }

  Future<void> removeChapters(Set<String> ids) async {
    await (_db.delete(
      _db.downloadedChapters,
    )..where((t) => t.id.isIn(ids))).go();
  }
}
