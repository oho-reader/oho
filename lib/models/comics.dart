import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../database/database.dart' as db;
import '../database/repositories/local.dart';
import '../services/import/archive.dart';
import 'history.dart';

/// Stable comic identity, independent of any list or reading entry point.
class ComicIdentity {
  const ComicIdentity(this.source, this.id);
  const ComicIdentity.local(String id) : this('local', id);

  final String source;
  final String id;

  String get key => jsonEncode([source, id]);
}

/// One chapter in logical reading order, independent of its storage or source.
///
/// [pageCount] must be positive and stable for this instance. [readPage] accepts
/// a zero-based index and returns encoded image bytes. Calls may be concurrent,
/// may fail asynchronously, and may be repeated to retry a failed page. The
/// implementation owns any source authentication, transport and temporary cache.
abstract interface class ReadingChapter {
  String get title;
  int get pageCount;
  Future<Uint8List> readPage(int index);
}

/// Reads normalized page files, independent of how the comic was imported.
class _LocalChapter implements ReadingChapter {
  const _LocalChapter({
    required this.title,
    required this._directory,
    required this.pageCount,
  });

  @override
  final String title;
  final Directory _directory;
  @override
  final int pageCount;

  @override
  Future<Uint8List> readPage(int index) async {
    RangeError.checkValueInInterval(index, 0, pageCount - 1, 'index');
    return File(p.join(_directory.path, '$index.page')).readAsBytes();
  }
}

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
  LocalCatalog(
    this._repository,
    this._directory, {
    this.history,
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory;

  static const maxArchiveBytes = 2 * 1024 * 1024 * 1024;

  final LocalCatalogRepository _repository;
  final Directory _directory;
  final Future<void> Function(Directory) _removeDirectory;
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
    await _directory.create(recursive: true);
    // Cleans up interrupted imports and files left after committed deletions.
    await for (final entry in _directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
  }

  Future<List<LocalComic>> list() async =>
      (await _repository.list()).map(_comic).toList();

  Stream<List<LocalComic>> watch() =>
      _repository.watch().map((rows) => rows.map(_comic).toList());

  ReadingChapter chapter(LocalComic comic) => _chapters.putIfAbsent(
    comic.id,
    () => _LocalChapter(
      title: comic.title,
      directory: Directory(p.join(_directory.path, comic.id)),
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
      final pageCount = await _stageArchive(id, contents);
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
        await _discardImport(id);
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
      await _removeFiles(comic.id);
      _chapters.remove(comic.id);
    }
  }

  static Future<void> _deleteDirectory(Directory directory) async {
    await directory.delete(recursive: true);
  }

  Future<void> _removeFiles(String name) async {
    final directory = Directory(p.join(_directory.path, name));
    if (await directory.exists()) await _removeDirectory(directory);
  }

  /// Prepares pages privately; metadata is published only after this completes.
  Future<int> _stageArchive(String id, Stream<List<int>> contents) async {
    final staging = Directory(p.join(_directory.path, '$id.pending'));
    await staging.create();
    final source = File(p.join(staging.path, 'source.zip'));
    final output = await source.open(mode: FileMode.write);
    try {
      var copied = 0;
      await for (final chunk in contents) {
        copied += chunk.length;
        if (copied > maxArchiveBytes) throw const FormatException('压缩包超过 2 GB');
        await output.writeFrom(chunk);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    final pageCount = await ArchiveImporter.extract(source.path, staging.path);
    await source.delete();
    await staging.rename(p.join(_directory.path, id));
    return pageCount;
  }

  Future<void> _discardImport(String id) async {
    await _removeFiles('$id.pending');
    await _removeFiles(id);
  }
}

/// Resolves identities without exposing source-specific files to callers.
class ReadingContent {
  ReadingContent._(this._local, this._comics);
  final LocalCatalog? _local;
  final Map<String, LocalComic> _comics;

  factory ReadingContent.from(LocalCatalog? local, List<LocalComic> comics) =>
      ReadingContent._(local, {for (final comic in comics) comic.id: comic});

  ReadingChapter? chapter(ComicIdentity identity) {
    final comic = identity.source == 'local' ? _comics[identity.id] : null;
    return comic == null ? null : _local!.chapter(comic);
  }

  Future<ReadingChapter?> availableChapter(ComicIdentity identity) async {
    final result = chapter(identity);
    if (result == null) return null;
    try {
      await result.readPage(0);
      return result;
    } catch (_) {
      return null;
    }
  }
}
