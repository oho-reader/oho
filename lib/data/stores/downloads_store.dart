import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';

typedef StoredDownloadTask = ({
  String id,
  String metadata,
  String state,
  int pageCount,
  String? error,
});

typedef StoredDownloadedChapter = ({String id, String metadata, int pageCount});

/// Queue and published chapters share the app connection. Publishing is atomic.
class DownloadsStore {
  DownloadsStore(this._db);
  final AppDatabase _db;

  Future<List<StoredDownloadTask>> tasks() async => [
    for (final row in await (_db.select(
      _db.downloadTasks,
    )..orderBy([(t) => OrderingTerm.asc(t.rowId)])).get())
      (
        id: row.id,
        metadata: row.metadata,
        state: row.state,
        pageCount: row.pageCount,
        error: row.error,
      ),
  ];

  Future<List<StoredDownloadedChapter>> chapters() async => [
    for (final row in await _db.select(_db.downloadedChapters).get())
      (id: row.id, metadata: row.metadata, pageCount: row.pageCount),
  ];

  static DownloadTaskRecord _taskRow(StoredDownloadTask task) =>
      DownloadTaskRecord(
        id: task.id,
        metadata: task.metadata,
        state: task.state,
        pageCount: task.pageCount,
        error: task.error,
      );

  Future<void> saveTask(StoredDownloadTask task) => _db
      .into(_db.downloadTasks)
      .insertOnConflictUpdate(_taskRow(task).toCompanion(false));

  Future<void> saveTasks(List<StoredDownloadTask> tasks) =>
      _db.transaction(() async {
        for (final task in tasks) {
          await saveTask(task);
        }
      });

  /// Queue order is insertion order. Replace rows atomically so progress writes
  /// keep their positions without a separate ordering schema.
  Future<void> reorderTasks(List<StoredDownloadTask> tasks) =>
      _db.transaction(() async {
        await _db.delete(_db.downloadTasks).go();
        await _db.batch(
          (batch) =>
              batch.insertAll(_db.downloadTasks, tasks.map(_taskRow).toList()),
        );
      });

  /// Publish files to the library and commit the batch transition together.
  Future<void> publish(
    StoredDownloadedChapter chapter, {
    required StoredDownloadTask completedTask,
    required Set<String> removeTaskIds,
  }) => _db.transaction(() async {
    await _db
        .into(_db.downloadedChapters)
        .insert(
          DownloadedChapterRecord(
            id: chapter.id,
            metadata: chapter.metadata,
            pageCount: chapter.pageCount,
          ),
        );
    if (removeTaskIds.isEmpty) {
      await saveTask(completedTask);
    } else {
      await removeTasks(removeTaskIds);
    }
  });

  Future<void> removeTasks(Set<String> ids) async {
    await (_db.delete(_db.downloadTasks)..where((t) => t.id.isIn(ids))).go();
  }

  Future<void> removeChapters(Set<String> ids) => _db.transaction(() async {
    await (_db.delete(
      _db.downloadedChapters,
    )..where((t) => t.id.isIn(ids))).go();
    await removeTasks(ids);
  });
}
