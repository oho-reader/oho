import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../content/reading_position.dart';
import '../../database/app_database.dart';
import '../../library/history/store.dart';
import '../archive/zip_chapter.dart';

/// Owns local comic metadata, private files, and interrupted-operation cleanup.
/// The application initializes one store before exposing it to pages.
class LocalComicStore {
  LocalComicStore(this._database, this._directory, {this.history});

  final HistoryStore? history;

  static const maxArchiveBytes = 2 * 1024 * 1024 * 1024;

  final AppDatabase _database;
  final Directory _directory;

  Future<void> initialize() async {
    await _directory.create(recursive: true);
    final ids = (await list()).map((comic) => comic.id).toSet();
    // Files become visible only after the database insert. This also finishes
    // file cleanup for deletions committed just before process termination.
    await for (final entry in _directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
  }

  Future<List<LocalComic>> list() =>
      (_database.select(_database.localComics)..orderBy([
            (table) => OrderingTerm.desc(table.importedAt),
            (table) => OrderingTerm.desc(table.rowId),
          ]))
          .get();

  ZipChapter chapter(LocalComic comic) => ZipChapter(
    title: comic.title,
    directory: p.join(_directory.path, comic.id),
    pageCount: comic.pageCount,
  );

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
    final staging = Directory(p.join(_directory.path, '$id.pending'));
    final destination = Directory(p.join(_directory.path, id));
    await staging.create();
    try {
      final source = File(p.join(staging.path, 'source.zip'));
      final output = await source.open(mode: FileMode.write);
      try {
        var copied = 0;
        await for (final chunk in contents) {
          copied += chunk.length;
          // Non-image content can make the source huge even when the selected
          // images are within the extraction budget. Check before each write.
          if (copied > maxArchiveBytes) {
            throw const FormatException('压缩包超过 2 GB');
          }
          await output.writeFrom(chunk);
        }
        await output.flush();
      } finally {
        await output.close();
      }
      final pageCount = await ZipChapter.extract(source.path, staging.path);
      await source.delete();
      await staging.rename(destination.path);
      final comic = LocalComic(
        id: id,
        title: p.basenameWithoutExtension(name),
        pageCount: pageCount,
        importedAt: DateTime.now(),
      );
      await _database.into(_database.localComics).insert(comic);
      return comic;
    } catch (error, stack) {
      // No record has been published. A failed cleanup is surfaced too; any
      // remaining private files will be retried by initialize on next startup.
      try {
        if (await staging.exists()) await staging.delete(recursive: true);
        if (await destination.exists()) {
          await destination.delete(recursive: true);
        }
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
    // Only IDs obtained from our records may become filesystem paths.
    final comics = await (_database.select(
      _database.localComics,
    )..where((table) => table.id.isIn(ids))).get();
    await _database.transaction(() async {
      await history?.delete(
        comics.map((comic) => ComicIdentity.local(comic.id)),
      );
      await (_database.delete(
        _database.localComics,
      )..where((table) => table.id.isIn(ids))).go();
    });
    for (final comic in comics) {
      final directory = Directory(p.join(_directory.path, comic.id));
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }
}
