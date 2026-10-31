import 'dart:convert';

import '../../database/database.dart' as db;
import '../../database/repositories/local.dart';
import '../history/history.dart';
import 'comics.dart';

/// The local catalog's persisted business data. File publication is a Service job.
class LocalComicsModel {
  LocalComicsModel(this._repository, {this.history});
  final LocalCatalogRepository _repository;
  final History? history;

  LocalComic _comic(db.LocalComic row) => LocalComic(
    id: row.id,
    title: row.title,
    pageCount: row.pageCount,
    importedAt: row.importedAt,
    chapters: List.unmodifiable(
      (jsonDecode(row.chapters) as List).map(
        (value) => LocalComicChapter.fromJson(value as Map),
      ),
    ),
  );
  Future<List<LocalComic>> list() async =>
      (await _repository.list()).map(_comic).toList();
  Stream<List<LocalComic>> watch() =>
      _repository.watch().map((rows) => rows.map(_comic).toList());
  Future<List<LocalComic>> findAll(Set<String> ids) async =>
      (await _repository.findAll(ids)).map(_comic).toList();
  Future<void> insert(LocalComic comic) {
    if (comic.pageCount <= 0 ||
        comic.id.isEmpty ||
        comic.title.isEmpty ||
        comic.chapters.isEmpty ||
        comic.chapters.any((chapter) => chapter.pageCount <= 0) ||
        comic.chapters.fold(0, (sum, chapter) => sum + chapter.pageCount) !=
            comic.pageCount) {
      throw ArgumentError('无效的本地漫画');
    }
    return _repository.insert(
      id: comic.id,
      title: comic.title,
      pageCount: comic.pageCount,
      importedAt: comic.importedAt,
      chapters: jsonEncode(
        comic.chapters.map((chapter) => chapter.toJson()).toList(),
      ),
    );
  }

  Future<List<LocalComic>> delete(Set<String> ids) async {
    final comics = await findAll(ids);
    await _repository.transaction(() async {
      await history?.delete(
        comics.map((comic) => ComicIdentity.local(comic.id)),
      );
      await _repository.delete(ids);
    });
    return comics;
  }
}
