import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';

class ReadLaterStore {
  ReadLaterStore(this._database, [ComicSnapshotsStore? snapshots])
    : _snapshots = snapshots ?? ComicSnapshotsStore(_database);

  final AppDatabase _database;
  final ComicSnapshotsStore _snapshots;
  int _lastAddedAtMicros = 0;

  Stream<List<ComicSummary>> watch() =>
      _snapshots.watch({_database.readLaterComics}, _load);

  Stream<Set<String>> watchKeys() => _database
      .customSelect(
        'SELECT source, comic_id FROM read_later_comics',
        readsFrom: {_database.readLaterComics},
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

  Future<List<ComicSummary>> _load() async {
    final rows =
        await (_database.select(_database.readLaterComics)..orderBy([
              (t) => OrderingTerm.desc(t.addedAtMicros),
              (t) => OrderingTerm.desc(t.rowId),
            ]))
            .get();
    final summaries = await _snapshots.loadMany(
      rows.map((row) => ComicIdentity(row.source, row.comicId)),
    );
    return [
      for (final row in rows)
        summaries[ComicIdentity(row.source, row.comicId).key] ??
            ComicSummary(
              sourceId: row.source,
              id: row.comicId,
              title: row.title,
              coverUrl: row.coverUrl,
            ),
    ];
  }

  Future<void> add(ComicSummary comic) => _database.transaction(() async {
    await _snapshots.seed(comic);
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastAddedAtMicros = now > _lastAddedAtMicros
        ? now
        : _lastAddedAtMicros + 1;
    await _database
        .into(_database.readLaterComics)
        .insert(
          ReadLaterEntry(
            source: comic.sourceId,
            comicId: comic.id,
            title: comic.title,
            coverUrl: null,
            summaryJson: null,
            addedAtMicros: _lastAddedAtMicros,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  });

  Future<void> delete(Iterable<ComicIdentity> comics) =>
      _database.transaction(() async {
        for (final comic in comics) {
          await (_database.delete(_database.readLaterComics)..where(
                (t) =>
                    t.source.equals(comic.source) & t.comicId.equals(comic.id),
              ))
              .go();
        }
      });
}
