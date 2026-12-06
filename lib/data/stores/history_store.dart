import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart' as db;
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';

class HistoryStore {
  HistoryStore(this._database, [ComicSnapshotsStore? snapshots])
    : _snapshots = snapshots ?? ComicSnapshotsStore(_database);

  final db.AppDatabase _database;
  final ComicSnapshotsStore _snapshots;
  int _lastReadAtMicros = 0;

  static HistoryEntry _entry(db.HistoryEntry row, ComicSummary? summary) =>
      HistoryEntry(
        identity: ComicIdentity(row.source, row.comicId),
        chapterId: row.chapterId,
        chapterNumber: row.chapterNumber,
        hasMultipleChapters: row.hasMultipleChapters,
        title: row.title,
        comicTitle: summary?.title ?? row.comicTitle,
        coverUrl: summary?.coverUrl ?? row.coverUrl,
        snapshot: summary,
        pageCount: row.pageCount,
        position: ReadingPosition(
          pageIndex: row.pageIndex,
          pageOffset: row.pageOffset,
          completed: row.completed,
        ),
        lastReadAt: DateTime.fromMicrosecondsSinceEpoch(row.lastReadAtMicros),
      );

  Stream<List<HistoryEntry>> watch() =>
      _snapshots.watch({_database.readingHistory}, _load);

  Stream<Set<String>> watchKeys() => _database
      .customSelect(
        'SELECT source, comic_id FROM reading_history',
        readsFrom: {_database.readingHistory},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            ComicIdentity(
              row.read<String>('source'),
              row.read<String>('comic_id'),
            ).key,
        },
      );

  Future<List<HistoryEntry>> _load() async {
    final rows =
        await (_database.select(_database.readingHistory)..orderBy([
              (t) => OrderingTerm.desc(t.lastReadAtMicros),
              (t) => OrderingTerm.desc(t.rowId),
            ]))
            .get();
    final summaries = await _snapshots.loadMany(
      rows.map((row) => ComicIdentity(row.source, row.comicId)),
    );
    return [
      for (final row in rows)
        _entry(row, summaries[ComicIdentity(row.source, row.comicId).key]),
    ];
  }

  Future<HistoryEntry?> find(ComicIdentity comic) async {
    final row =
        await (_database.select(_database.readingHistory)..where(
              (t) => t.source.equals(comic.source) & t.comicId.equals(comic.id),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return _entry(row, await _snapshots.load(comic));
  }

  Future<void> save({
    required ComicIdentity comic,
    required String chapterId,
    required int chapterNumber,
    required bool hasMultipleChapters,
    required String title,
    ComicSummary? summary,
    required int pageCount,
    required ReadingPosition position,
  }) => _database.transaction(() async {
    await _snapshots.seed(
      summary ??
          ComicSummary(sourceId: comic.source, id: comic.id, title: title),
    );
    final now = DateTime.now().microsecondsSinceEpoch;
    // Keep rapid reads ordered even when the platform clock has low resolution.
    _lastReadAtMicros = now > _lastReadAtMicros ? now : _lastReadAtMicros + 1;
    await _database
        .into(_database.readingHistory)
        .insertOnConflictUpdate(
          db.HistoryEntry(
            source: comic.source,
            comicId: comic.id,
            chapterId: chapterId,
            chapterNumber: chapterNumber,
            hasMultipleChapters: hasMultipleChapters,
            title: title,
            comicTitle: null,
            coverUrl: null,
            summaryJson: null,
            pageCount: pageCount,
            pageIndex: position.pageIndex,
            pageOffset: position.pageOffset,
            completed: position.completed,
            lastReadAtMicros: _lastReadAtMicros,
          ),
        );
  });

  Future<void> delete(Iterable<ComicIdentity> comics) =>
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
