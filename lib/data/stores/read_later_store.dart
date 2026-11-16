import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/domain/comic.dart';

typedef StoredReadLaterEntry = ({
  String source,
  String comicId,
  String title,
  String? coverUrl,
  String? summaryJson,
  int addedAtMicros,
});

class ReadLaterStore {
  ReadLaterStore(this._database);
  final AppDatabase _database;
  int _lastAddedAtMicros = 0;

  Stream<List<StoredReadLaterEntry>> watch() => _database
      .customSelect(
        // Drift caches watches by SQL and arguments, not by readsFrom.
        'SELECT 1 AS read_later_watch',
        readsFrom: {_database.readLaterComics, _database.comicSnapshots},
      )
      .watch()
      .asyncMap((_) async {
        final rows =
            await (_database.select(_database.readLaterComics)..orderBy([
                  (t) => OrderingTerm.desc(t.addedAtMicros),
                  (t) => OrderingTerm.desc(t.rowId),
                ]))
                .get();
        final content = await ComicSnapshotsStore(
          _database,
        ).loadMany(rows.map((row) => ComicIdentity(row.source, row.comicId)));
        return [
          for (final row in rows)
            (
              source: row.source,
              comicId: row.comicId,
              addedAtMicros: row.addedAtMicros,
              title:
                  content[ComicIdentity(row.source, row.comicId).key]?['title']
                      as String? ??
                  row.title,
              coverUrl:
                  content[ComicIdentity(
                        row.source,
                        row.comicId,
                      ).key]?['coverUrl']
                      as String?,
              summaryJson:
                  content.containsKey(
                    ComicIdentity(row.source, row.comicId).key,
                  )
                  ? jsonEncode(
                      content[ComicIdentity(row.source, row.comicId).key],
                    )
                  : null,
            ),
        ];
      });

  Future<void> add({
    required String source,
    required String comicId,
    required String title,
    String? coverUrl,
    String? summaryJson,
  }) => _database.transaction(() async {
    await ComicSnapshotsStore(_database).seed(
      source,
      comicId,
      summaryJson == null
          ? {'id': comicId, 'title': title, 'coverUrl': coverUrl, 'fields': {}}
          : Map<String, Object?>.from(jsonDecode(summaryJson) as Map),
    );
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastAddedAtMicros = now > _lastAddedAtMicros
        ? now
        : _lastAddedAtMicros + 1;
    await _database
        .into(_database.readLaterComics)
        .insert(
          ReadLaterEntry(
            source: source,
            comicId: comicId,
            title: title,
            coverUrl: null,
            summaryJson: null,
            addedAtMicros: _lastAddedAtMicros,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  });

  Future<void> delete(Iterable<({String source, String id})> comics) =>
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
