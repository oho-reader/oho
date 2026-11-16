import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/comic.dart';

typedef StoredHistoryEntry = ({
  String source,
  String comicId,
  String chapterId,
  int chapterNumber,
  bool hasMultipleChapters,
  String title,
  String? comicTitle,
  String? coverUrl,
  String? summaryJson,
  int pageCount,
  int pageIndex,
  double pageOffset,
  bool completed,
  int lastReadAtMicros,
});

class HistoryStore {
  HistoryStore(this._database);

  final AppDatabase _database;
  int _lastReadAtMicros = 0;

  static StoredHistoryEntry _record(HistoryEntry row) => (
    source: row.source,
    comicId: row.comicId,
    chapterId: row.chapterId,
    chapterNumber: row.chapterNumber,
    hasMultipleChapters: row.hasMultipleChapters,
    title: row.title,
    comicTitle: row.comicTitle,
    coverUrl: row.coverUrl,
    summaryJson: row.summaryJson,
    pageCount: row.pageCount,
    pageIndex: row.pageIndex,
    pageOffset: row.pageOffset,
    completed: row.completed,
    lastReadAtMicros: row.lastReadAtMicros,
  );

  Stream<List<StoredHistoryEntry>> watch() => _database
      .customSelect(
        // Drift caches watches by SQL and arguments, not by readsFrom.
        'SELECT 1 AS history_watch',
        readsFrom: {_database.readingHistory, _database.comicSnapshots},
      )
      .watch()
      .asyncMap((_) async {
        final rows =
            await (_database.select(_database.readingHistory)..orderBy([
                  (t) => OrderingTerm.desc(t.lastReadAtMicros),
                  (t) => OrderingTerm.desc(t.rowId),
                ]))
                .get();
        final content = await ComicSnapshotsStore(
          _database,
        ).loadMany(rows.map((row) => ComicIdentity(row.source, row.comicId)));
        return [
          for (final row in rows)
            _record(
              _withContent(
                row,
                content[ComicIdentity(row.source, row.comicId).key],
              ),
            ),
        ];
      });

  Future<StoredHistoryEntry> _canonical(HistoryEntry row) async {
    final json = await ComicSnapshotsStore(_database)
        .load(row.source, row.comicId);
    return _record(_withContent(row, json));
  }

  HistoryEntry _withContent(HistoryEntry row, Map<String, Object?>? json) {
    return row.copyWith(
      comicTitle: Value(json?['title'] as String?),
      coverUrl: Value(json?['coverUrl'] as String?),
      summaryJson: Value(json == null ? null : jsonEncode(json)),
    );
  }

  Future<StoredHistoryEntry?> find(String source, String id) async {
    final row =
        await (_database.select(_database.readingHistory)
              ..where((t) => t.source.equals(source) & t.comicId.equals(id)))
            .getSingleOrNull();
    return row == null ? null : _canonical(row);
  }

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
  }) => _database.transaction(() async {
    await ComicSnapshotsStore(_database).seed(
      source,
      comicId,
      summaryJson == null
          ? {
              'id': comicId,
              'title': comicTitle ?? title,
              'coverUrl': coverUrl,
              'fields': {},
            }
          : Map<String, Object?>.from(jsonDecode(summaryJson) as Map),
    );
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
            comicTitle: null,
            coverUrl: null,
            summaryJson: null,
            pageCount: pageCount,
            pageIndex: pageIndex,
            pageOffset: pageOffset,
            completed: completed,
            lastReadAtMicros: _lastReadAtMicros,
          ),
        );
  });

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
