import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../models/comics/comics.dart';
import '../../models/comics/local.dart';
import '../../models/history/history.dart';
import '../import/archive.dart';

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

/// Local records, import and deletion flows, independent of favorites.
class LocalComicsService {
  LocalComicsService(
    this.model,
    this._directory, {
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory;

  static const supportedExtensions = ArchiveImporter.supportedExtensions;
  static const maxArchiveBytes = 2 * 1024 * 1024 * 1024;

  final LocalComicsModel model;
  final Directory _directory;
  final Future<void> Function(Directory) _removeDirectory;
  final Map<String, ReadingChapter> _chapters = {};
  History? get history => model.history;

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

  Future<List<LocalComic>> list() => model.list();

  Stream<List<LocalComic>> watch() => model.watch();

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
    if (extension.isEmpty ||
        !supportedExtensions.contains(extension.substring(1))) {
      throw const FormatException('请选择 ZIP/CBZ、RAR/CBR 或 7Z/CB7 文件');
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
      await model.insert(comic);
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
    final comics = await model.delete(ids);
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
    final source = File(p.join(staging.path, 'source.archive'));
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
