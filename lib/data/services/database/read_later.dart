import 'package:drift/drift.dart';
import 'package:oho/data/services/database/database.dart';

class ReadLaterStore {
  ReadLaterStore(this._database);
  final AppDatabase _database;
  int _lastAddedAtMicros = 0;

  Stream<List<ReadLaterEntry>> watch() =>
      (_database.select(_database.readLaterComics)..orderBy([
            (t) => OrderingTerm.desc(t.addedAtMicros),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
          .watch();

  Future<void> add({
    required String source,
    required String comicId,
    required String title,
    String? coverUrl,
    String? summaryJson,
  }) async {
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
            coverUrl: coverUrl,
            summaryJson: summaryJson,
            addedAtMicros: _lastAddedAtMicros,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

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
