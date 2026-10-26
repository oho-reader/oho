import 'package:drift/drift.dart';

import '../../content/reading_position.dart';
import '../../database/app_database.dart';

/// History and progress are one record. Other modules use this interface rather
/// than accessing library tables, including inside a shared DB transaction.
class HistoryStore {
  HistoryStore(this._database);

  final AppDatabase _database;
  int _lastReadAtMicros = 0;

  Stream<List<HistoryEntry>> watch() =>
      (_database.select(_database.readingHistory)..orderBy([
            (table) => OrderingTerm.desc(table.lastReadAtMicros),
            (table) => OrderingTerm.desc(table.rowId),
          ]))
          .watch();

  Future<HistoryEntry?> find(ComicIdentity comic) =>
      (_database.select(_database.readingHistory)..where(
            (table) =>
                table.source.equals(comic.source) &
                table.comicId.equals(comic.id),
          ))
          .getSingleOrNull();

  Future<void> save({
    required ComicIdentity comic,
    required String chapterId,
    required String title,
    required int pageCount,
    required ReadingPosition position,
  }) async {
    if (pageCount <= 0 ||
        position.pageIndex < 0 ||
        position.pageIndex >= pageCount ||
        !position.pageOffset.isFinite ||
        position.pageOffset < 0 ||
        position.pageOffset > 1) {
      throw ArgumentError('无效的阅读位置');
    }
    final now = DateTime.now().microsecondsSinceEpoch;
    // Some platform clocks tick in milliseconds. Keep rapid reads ordered too.
    _lastReadAtMicros = now > _lastReadAtMicros ? now : _lastReadAtMicros + 1;
    await _database
        .into(_database.readingHistory)
        .insertOnConflictUpdate(
          HistoryEntry(
            source: comic.source,
            comicId: comic.id,
            chapterId: chapterId,
            title: title,
            pageCount: pageCount,
            pageIndex: position.pageIndex,
            pageOffset: position.pageOffset,
            completed: position.completed,
            lastReadAtMicros: _lastReadAtMicros,
          ),
        );
  }

  Future<void> delete(Iterable<ComicIdentity> comics) async {
    await _database.transaction(() async {
      for (final comic in comics) {
        await (_database.delete(_database.readingHistory)..where(
              (table) =>
                  table.source.equals(comic.source) &
                  table.comicId.equals(comic.id),
            ))
            .go();
      }
    });
  }
}

extension HistoryEntryProgress on HistoryEntry {
  DateTime get lastReadAt =>
      DateTime.fromMicrosecondsSinceEpoch(lastReadAtMicros);
  ComicIdentity get identity => ComicIdentity(source, comicId);
  ReadingPosition get position => ReadingPosition(
    pageIndex: pageIndex,
    pageOffset: pageOffset,
    completed: completed,
  );
}
