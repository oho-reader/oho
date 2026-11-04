import 'package:drift/drift.dart';
import 'package:oho/data/services/database/database.dart';

class HistoryStore {
  HistoryStore(this._database);

  final AppDatabase _database;
  int _lastReadAtMicros = 0;

  Stream<List<HistoryEntry>> watch() =>
      (_database.select(_database.readingHistory)..orderBy([
            (t) => OrderingTerm.desc(t.lastReadAtMicros),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
          .watch();

  Future<HistoryEntry?> find(String source, String id) =>
      (_database.select(_database.readingHistory)
            ..where((t) => t.source.equals(source) & t.comicId.equals(id)))
          .getSingleOrNull();

  Future<void> save({
    required String source,
    required String comicId,
    required String chapterId,
    required int chapterNumber,
    required bool hasMultipleChapters,
    required String title,
    String? comicTitle,
    String? coverUrl,
    String? summaryJson,
    required int pageCount,
    required int pageIndex,
    required double pageOffset,
    required bool completed,
  }) async {
    final now = DateTime.now().microsecondsSinceEpoch;
    // Keep rapid reads ordered even when the platform clock has low resolution.
    _lastReadAtMicros = now > _lastReadAtMicros ? now : _lastReadAtMicros + 1;
    await _database
        .into(_database.readingHistory)
        .insertOnConflictUpdate(
          HistoryEntry(
            source: source,
            comicId: comicId,
            chapterId: chapterId,
            chapterNumber: chapterNumber,
            hasMultipleChapters: hasMultipleChapters,
            title: title,
            comicTitle: comicTitle,
            coverUrl: coverUrl,
            summaryJson: summaryJson,
            pageCount: pageCount,
            pageIndex: pageIndex,
            pageOffset: pageOffset,
            completed: completed,
            lastReadAtMicros: _lastReadAtMicros,
          ),
        );
  }

  Future<void> delete(Iterable<({String source, String id})> comics) =>
      _database.transaction(() async {
        for (final comic in comics) {
          await (_database.delete(_database.readingHistory)..where(
                (t) =>
                    t.source.equals(comic.source) & t.comicId.equals(comic.id),
              ))
              .go();
        }
      });
}
