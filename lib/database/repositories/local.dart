import 'package:drift/drift.dart';

import '../database.dart';

class LocalCatalogRepository {
  LocalCatalogRepository(this._database);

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
        );
  }

  Future<void> delete(Set<String> ids) async {
    await (_database.delete(
      _database.localComics,
    )..where((t) => t.id.isIn(ids))).go();
  }

  /// Coordinates catalog and history writes on the same shared connection.
  Future<T> transaction<T>(Future<T> Function() action) =>
      _database.transaction(action);
}
