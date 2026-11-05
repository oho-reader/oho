import 'package:drift/drift.dart';
import 'package:oho/data/services/database/database.dart';

class LocalComicsStore {
  LocalComicsStore(this._database);

  final AppDatabase _database;

  Future<List<LocalComic>> list() =>
      (_database.select(_database.localComics)..orderBy([
            (t) => OrderingTerm.desc(t.importedAt),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
          .get();

  Stream<List<LocalComic>> watch() =>
      (_database.select(_database.localComics)..orderBy([
            (t) => OrderingTerm.desc(t.importedAt),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
          .watch();

  Future<List<LocalComic>> findAll(Set<String> ids) => (_database.select(
    _database.localComics,
  )..where((t) => t.id.isIn(ids))).get();

  Future<void> insert({
    required String id,
    required String title,
    required int pageCount,
    required DateTime importedAt,
    required String chapters,
  }) async {
    await _database
        .into(_database.localComics)
        .insert(
          LocalComic(
            id: id,
            title: title,
            pageCount: pageCount,
            importedAt: importedAt,
            chapters: chapters,
          ),
          mode: InsertMode.insertOrReplace,
        );
  }

  Future<void> delete(Set<String> ids) => _database.transaction(() async {
    final records = await findAll(ids);
    await _deleteHistory(records.map((comic) => comic.id).toSet());
    await (_database.delete(
      _database.localComics,
    )..where((t) => t.id.isIn(ids))).go();
  });

  /// Part of the catalog deletion transaction, before files are removed.
  Future<void> _deleteHistory(Set<String> ids) async {
    await (_database.delete(
      _database.readingHistory,
    )..where((t) => t.source.equals('local') & t.comicId.isIn(ids))).go();
  }
}
