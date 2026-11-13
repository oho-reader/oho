import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:oho/data/services/local/archive.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/imported_comic.dart';

/// Reads normalized page files, independent of the original container format.
class LocalChapterFiles implements ChapterContent {
  const LocalChapterFiles({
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

class _ImportBudget {
  int pages = 0;
  int bytes = 0;
  void addBytes(int count) {
    bytes += count;
    if (bytes > ArchiveImporter.maxExtractedBytes) {
      throw const FormatException('整本漫画图片总量超过 2 GB');
    }
  }

  void addPage() {
    if (++pages > ArchiveImporter.maxPages) {
      throw const FormatException('整本漫画图片数量超过 10000 张');
    }
  }
}

/// Private files, staging and rollback. The repository publishes the catalog.
class ImportedComicFiles {
  ImportedComicFiles(
    this.directory, {
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory;
  static const supportedExtensions = ArchiveImporter.supportedExtensions;
  static const maxArchiveBytes = ArchiveImporter.maxExtractedBytes;
  final Directory directory;
  final Future<void> Function(Directory) _removeDirectory;

  Future<void> initialize(Map<String, String> catalogs) async {
    await directory.create(recursive: true);
    for (final entry in catalogs.entries) {
      final previous = Directory(
        p.join(directory.path, '${entry.key}.previous'),
      );
      if (!await previous.exists()) continue;
      final current = Directory(p.join(directory.path, entry.key));
      final marker = File(p.join(current.path, 'catalog.json'));
      // Recover a replacement interrupted between filesystem publication and
      // the database commit. Never discard the only matching previous copy.
      if (await marker.exists() && await marker.readAsString() == entry.value) {
        await previous.delete(recursive: true);
      } else {
        if (await current.exists()) await current.delete(recursive: true);
        await previous.rename(current.path);
      }
    }
    await for (final entry in directory.list(followLinks: false)) {
      if (!catalogs.containsKey(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
  }

  Future<void> markCatalog(Directory staging, String catalog) =>
      File(p.join(staging.path, 'catalog.json'))
          .writeAsString(catalog, flush: true);

  ChapterContent chapter(String comicId, ImportedChapterInfo chapter) =>
      LocalChapterFiles(
        title: chapter.title,
        directory: Directory(
          p.join(directory.path, comicId, chapter.fileId ?? chapter.id),
        ),
        pageCount: chapter.pageCount,
      );
  Future<Directory> createStaging(String id) =>
      Directory(p.join(directory.path, '$id.pending')).create();
  Future<void> publish(Directory staging, String id) async {
    await staging.rename(p.join(directory.path, id));
  }

  static Future<void> _deleteDirectory(Directory directory) =>
      directory.delete(recursive: true);
  Future<void> remove(String name) async {
    final folder = Directory(p.join(directory.path, name));
    if (await folder.exists()) await _removeDirectory(folder);
  }

  Future<void> rename(String from, String to) async {
    await Directory(p.join(directory.path, from))
        .rename(p.join(directory.path, to));
  }

  Future<List<ImportedChapterInfo>> preparePlan(
    PlannedComic comic,
    Directory staging,
    ImportCancellation cancellation,
  ) async {
    final budget = _ImportBudget();
    final chapters = <ImportedChapterInfo>[];
    for (var i = 0; i < comic.chapters.length; i++) {
      final chapter = comic.chapters[i];
      final fileId = i == 0 ? 'main' : '$i';
      final destination = await Directory(p.join(staging.path, fileId))
          .create();
      for (var page = 0; page < chapter.images.length; page++) {
        cancellation.check();
        budget.addPage();
        await _copyImage(
          chapter.images[page],
          File(p.join(destination.path, '$page.page')),
          budget,
          cancellation,
        );
      }
      chapters.add(
        ImportedChapterInfo(
          id: chapter.id,
          title: chapter.title,
          pageCount: chapter.images.length,
          fileId: fileId,
        ),
      );
    }
    cancellation.check();
    return chapters;
  }

  Future<List<ImportedChapterInfo>> prepareChapters(
    ImportedComic comic,
    List<ImportedChapterInfo> chapters,
    Directory staging,
  ) async {
    for (final chapter in chapters) {
      final fileId = chapter.fileId ?? chapter.id;
      final destination = await Directory(p.join(staging.path, fileId))
          .create();
      for (var page = 0; page < chapter.pageCount; page++) {
        await File(p.join(directory.path, comic.id, fileId, '$page.page'))
            .copy(p.join(destination.path, '$page.page'));
      }
    }
    return chapters;
  }

  static Future<void> _copyImage(
    ImportEntry source,
    File destination,
    _ImportBudget budget,
    ImportCancellation cancellation,
  ) async {
    final remaining = ArchiveImporter.maxExtractedBytes - budget.bytes;
    final count = await source.writeTo(
      destination.path,
      maxBytes: remaining < ArchiveImporter.maxImageBytes
          ? remaining
          : ArchiveImporter.maxImageBytes,
      checkCancellation: cancellation.check,
    );
    budget.addBytes(count);
  }
}
