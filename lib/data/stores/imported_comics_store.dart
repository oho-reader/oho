import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';

typedef StoredImportedComic = ({
  String id,
  String title,
  int pageCount,
  DateTime importedAt,
  String chapters,
});

class ImportedComicsStore {
  ImportedComicsStore(this._database);

  final AppDatabase _database;

  static StoredImportedComic _record(LocalComic row) => (
    id: row.id,
    title: row.title,
    pageCount: row.pageCount,
    importedAt: row.importedAt,
    chapters: row.chapters,
  );

  Future<List<StoredImportedComic>> list() =>
      (_database.select(_database.localComics)..orderBy([
            (t) => OrderingTerm.desc(t.importedAt),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
          .get()
          .then((rows) => rows.map(_record).toList());

  Stream<List<StoredImportedComic>> watch() =>
      (_database.select(_database.localComics)..orderBy([
            (t) => OrderingTerm.desc(t.importedAt),
            (t) => OrderingTerm.desc(t.rowId),
          ]))
          .watch()
          .map((rows) => rows.map(_record).toList());

  Future<List<StoredImportedComic>> findAll(Set<String> ids) =>
      (_database.select(_database.localComics)..where((t) => t.id.isIn(ids)))
          .get()
          .then((rows) => rows.map(_record).toList());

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
