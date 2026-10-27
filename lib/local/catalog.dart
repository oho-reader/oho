import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../database/database.dart' as db;
import '../database/repositories/local.dart';
import '../io/files/comics.dart';
import '../content/comic_identity.dart';
import '../content/reading_chapter.dart';
import '../library/history.dart';

class LocalComic {
  const LocalComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
  });

  final String id;
  final String title;
  final int pageCount;
  final DateTime importedAt;
}

/// Local records, import and deletion flows, independent of favorites.
class LocalCatalog {
  LocalCatalog(this._repository, this._storage, {this.history});

  final LocalCatalogRepository _repository;
  final ComicStorage _storage;
  final Map<String, ReadingChapter> _chapters = {};
  final History? history;

  LocalComic _comic(db.LocalComic row) => LocalComic(
    id: row.id,
    title: row.title,
    pageCount: row.pageCount,
    importedAt: row.importedAt,
  );

  Future<void> initialize() async {
    final ids = (await list()).map((comic) => comic.id).toSet();
    await _storage.initialize(ids);
  }

  Future<List<LocalComic>> list() async =>
      (await _repository.list()).map(_comic).toList();

  ReadingChapter chapter(LocalComic comic) => _chapters.putIfAbsent(
    comic.id,
    () => _storage.chapter(
      id: comic.id,
      title: comic.title,
      pageCount: comic.pageCount,
    ),
  );

  /// Publishes a record only after its private files are ready.
  Future<LocalComic> importArchive(
    String name,
    Stream<List<int>> contents,
  ) async {
    final extension = p.extension(name).toLowerCase();
    if (extension != '.zip' && extension != '.cbz') {
      throw const FormatException('请选择 ZIP 或 CBZ 文件');
    }
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    try {
      final pageCount = await _storage.stageArchive(id, contents);
      final comic = LocalComic(
        id: id,
        title: p.basenameWithoutExtension(name),
        pageCount: pageCount,
        importedAt: DateTime.now(),
      );
      await _repository.insert(
        id: comic.id,
        title: comic.title,
        pageCount: comic.pageCount,
        importedAt: comic.importedAt,
      );
      return comic;
    } catch (error, stack) {
      try {
        await _storage.discardImport(id);
      } catch (cleanupError) {
        Error.throwWithStackTrace(
          FileSystemException('导入失败：$error；清理残留失败：$cleanupError'),
          stack,
        );
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> delete(Set<String> ids) async {
    if (ids.isEmpty) return;
    // Only IDs from persisted records may become filesystem paths.
    final comics = await _repository.findAll(ids);
    await _repository.transaction(() async {
      await history?.delete(
        comics.map((comic) => ComicIdentity.local(comic.id)),
      );
      await _repository.delete(ids);
    });
    for (final comic in comics) {
      // Keep the chapter stable while history streams rebuild the old list.
      // Otherwise a new cover read can race Windows file deletion.
      await _storage.delete(comic.id);
      _chapters.remove(comic.id);
    }
  }
}
