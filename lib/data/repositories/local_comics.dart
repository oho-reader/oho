import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:oho/data/repositories/history.dart';
import 'package:oho/data/services/database/database.dart' as db;
import 'package:oho/data/services/database/local_comics.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/files.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/imported_comic.dart';

/// Local records, import and deletion flows, independent of favorites.
class ImportedComicsRepository {
  ImportedComicsRepository(
    this._repository,
    Directory directory, {
    this.history,
    this.log,
    Future<void> Function(Directory)? removeDirectory,
  }) : _files = LocalComicFiles(directory, removeDirectory: removeDirectory);

  static const supportedExtensions = LocalComicFiles.supportedExtensions;
  static const maxArchiveBytes = LocalComicFiles.maxArchiveBytes;

  final AppLog? log;
  final LocalComicsStore _repository;
  final HistoryRepository? history;
  final LocalComicFiles _files;
  final Map<String, ChapterContent> _chapters = {};

  Future<void> initialize() async {
    final ids = (await list()).map((comic) => comic.id).toSet();
    await _files.initialize(ids);
  }

  ImportedComic _comic(db.LocalComic row) => ImportedComic(
    id: row.id,
    title: row.title,
    pageCount: row.pageCount,
    importedAt: row.importedAt,
    chapters: List.unmodifiable(
      (jsonDecode(row.chapters) as List).map(
        (value) => ImportedChapterInfo.fromJson(value as Map),
      ),
    ),
  );
  Future<List<ImportedComic>> list() async =>
      (await _repository.list()).map(_comic).toList();
  Stream<List<ImportedComic>> watch() =>
      _repository.watch().map((rows) => rows.map(_comic).toList());
  Future<void> _insert(ImportedComic comic) {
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

  ChapterContent chapter(ImportedComic comic, [String? chapterId]) {
    final metadata = chapterId == null
        ? comic.chapters.first
        : comic.chapters
              .where((chapter) => chapter.id == chapterId)
              .firstOrNull;
    if (metadata == null) throw const FormatException('章节不存在');
    return _chapters.putIfAbsent(
      '${comic.id}/${metadata.id}',
      () => _files.chapter(comic.id, metadata),
    );
  }

  Future<ImportedComic> importArchive(
    String name,
    Stream<List<int>> contents,
  ) => _publish(
    LocalComicFiles.archiveTitle(name),
    (staging) => _files.prepareArchive(name, contents, staging),
  );

  Future<ImportedComic> importDirectory(
    String path,
    LocalDirectoryImport type,
  ) => importDirectoryEntry(ImportEntry.directory(path), type);

  Future<ImportedComic> importDirectoryEntry(
    ImportEntry source,
    LocalDirectoryImport type,
  ) => _publish(
    source.name,
    (staging) => _files.prepareDirectory(source, type, staging),
  );

  /// Publishes a record only after every chapter's private files are ready.
  Future<ImportedComic> _publish(
    String title,
    Future<List<ImportedChapterInfo>> Function(Directory) prepare,
  ) async {
    final operation = log?.newOperation();
    final watch = Stopwatch()..start();
    log?.record(LogLevel.info, 'import', 'started', operation: operation);
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    try {
      final staging = await _files.createStaging(id);
      final chapters = await prepare(staging);
      await _files.publish(staging, id);
      final comic = ImportedComic(
        id: id,
        title: title,
        pageCount: chapters.fold(0, (sum, chapter) => sum + chapter.pageCount),
        importedAt: DateTime.now(),
        chapters: List.unmodifiable(chapters),
      );
      await _insert(comic);
      log?.record(
        LogLevel.info,
        'import',
        'completed',
        operation: operation,
        fields: {
          'durationMs': watch.elapsedMilliseconds,
          'pages': comic.pageCount,
        },
      );
      return comic;
    } catch (error, stack) {
      log?.record(
        LogLevel.error,
        'import',
        'failed',
        operation: operation,
        fields: {'durationMs': watch.elapsedMilliseconds},
        error: error,
        stack: stack,
      );
      try {
        await _files.discard(id);
      } catch (cleanupError, cleanupStack) {
        log?.record(
          LogLevel.warning,
          'import',
          'cleanup_failed',
          operation: operation,
          error: cleanupError,
          stack: cleanupStack,
        );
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
    final comics = (await _repository.findAll(ids)).map(_comic).toList();
    await _repository.delete(ids);
    for (final comic in comics) {
      await _files.remove(comic.id);
      _chapters.removeWhere((key, _) => key.startsWith('${comic.id}/'));
    }
  }
}
