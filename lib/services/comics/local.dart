import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../models/comics/comics.dart';
import '../../models/comics/local.dart';
import '../../models/history/history.dart';
import '../../utils/natural_compare.dart';
import '../import/archive.dart';
import '../import/directory.dart';

enum LocalDirectoryImport { images, archives, chapterFolders }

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

/// One budget shared by all chapters, including actual bytes copied from files.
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
    pages++;
    if (pages > ArchiveImporter.maxPages) {
      throw const FormatException('整本漫画图片数量超过 10000 张');
    }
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

  ReadingChapter chapter(LocalComic comic, [String? chapterId]) {
    final metadata = chapterId == null
        ? comic.chapters.first
        : comic.chapters
              .where((chapter) => chapter.id == chapterId)
              .firstOrNull;
    if (metadata == null) throw const FormatException('章节不存在');
    return _chapters.putIfAbsent(
      '${comic.id}/${metadata.id}',
      () => _LocalChapter(
        title: metadata.title,
        directory: Directory(p.join(_directory.path, comic.id, metadata.id)),
        pageCount: metadata.pageCount,
      ),
    );
  }

  Future<LocalComic> importArchive(String name, Stream<List<int>> contents) {
    if (!_isArchive(name)) {
      throw const FormatException('请选择 ZIP/CBZ、RAR/CBR 或 7Z/CB7 文件');
    }
    final title = p.basenameWithoutExtension(name);
    return _publish(title, (staging) async {
      final destination = await Directory(p.join(staging.path, 'main'))
          .create();
      final count = await _extractArchive(
        contents,
        destination,
        _ImportBudget(),
      );
      return [LocalComicChapter(id: 'main', title: title, pageCount: count)];
    });
  }

  Future<LocalComic> importDirectory(String path, LocalDirectoryImport type) =>
      importDirectoryEntry(ImportEntry.directory(path), type);

  Future<LocalComic> importDirectoryEntry(
    ImportEntry source,
    LocalDirectoryImport type,
  ) {
    final title = source.name;
    return _publish(title, (staging) async {
      final budget = _ImportBudget();
      final chapters = <LocalComicChapter>[];
      final entries = await source.children();
      entries.sort((a, b) => naturalCompare(a.name, b.name));

      Future<void> addImages(ImportEntry folder, String name) async {
        final images = await _images(folder);
        if (images.isEmpty) return;
        final id = chapters.isEmpty ? 'main' : '${chapters.length}';
        final destination = await Directory(p.join(staging.path, id)).create();
        for (var index = 0; index < images.length; index++) {
          final image = images[index];
          try {
            budget.addPage();
            await _copyImage(
              image,
              File(p.join(destination.path, '$index.page')),
              budget,
            );
          } catch (error) {
            throw FileSystemException('图片导入失败：$error', image.path);
          }
        }
        chapters.add(
          LocalComicChapter(id: id, title: name, pageCount: images.length),
        );
      }

      switch (type) {
        case LocalDirectoryImport.images:
          await addImages(source, title);
        case LocalDirectoryImport.archives:
          for (final entry in entries) {
            if (entry.isDirectory || !_isArchive(entry.name)) continue;
            final id = chapters.isEmpty ? 'main' : '${chapters.length}';
            final destination = await Directory(p.join(staging.path, id))
                .create();
            try {
              final count = await _extractArchive(
                entry.openRead(),
                destination,
                budget,
              );
              chapters.add(
                LocalComicChapter(
                  id: id,
                  title: p.basenameWithoutExtension(entry.name),
                  pageCount: count,
                ),
              );
            } catch (error) {
              throw FileSystemException('章节导入失败：$error', entry.path);
            }
          }
        case LocalDirectoryImport.chapterFolders:
          for (final entry in entries) {
            if (entry.isDirectory) {
              await addImages(entry, entry.name);
            }
          }
      }
      if (chapters.isEmpty) throw const FormatException('目录中没有可导入的章节或图片');
      return chapters;
    });
  }

  static bool _isArchive(String name) => supportedExtensions.contains(
    p.extension(name).toLowerCase().replaceFirst('.', ''),
  );

  static Future<List<ImportEntry>> _images(ImportEntry directory) async {
    final images = (await directory.children())
        .where(
          (entry) =>
              !entry.isDirectory &&
              ArchiveImporter.imageExtensions.contains(
                p.extension(entry.name).toLowerCase(),
              ),
        )
        .toList();
    images.sort((a, b) => naturalCompare(a.name, b.name));
    return images;
  }

  static Future<void> _copyImage(
    ImportEntry source,
    File destination,
    _ImportBudget budget,
  ) async {
    final output = await destination.open(mode: FileMode.write);
    var copied = 0;
    try {
      await for (final chunk in source.openRead()) {
        copied += chunk.length;
        if (copied > ArchiveImporter.maxImageBytes) {
          throw const FormatException('图片超过 64 MB');
        }
        budget.addBytes(chunk.length);
        await output.writeFrom(chunk);
      }
      if (copied == 0) throw const FormatException('图片为空');
      await output.flush();
    } finally {
      await output.close();
    }
  }

  /// Publishes a record only after every chapter's private files are ready.
  Future<LocalComic> _publish(
    String title,
    Future<List<LocalComicChapter>> Function(Directory) prepare,
  ) async {
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final staging = Directory(p.join(_directory.path, '$id.pending'));
    try {
      await staging.create();
      final chapters = await prepare(staging);
      await staging.rename(p.join(_directory.path, id));
      final comic = LocalComic(
        id: id,
        title: title,
        pageCount: chapters.fold(0, (sum, chapter) => sum + chapter.pageCount),
        importedAt: DateTime.now(),
        chapters: List.unmodifiable(chapters),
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
      await _removeFiles(comic.id);
      _chapters.removeWhere((key, _) => key.startsWith('${comic.id}/'));
    }
  }

  static Future<void> _deleteDirectory(Directory directory) async {
    await directory.delete(recursive: true);
  }

  Future<void> _removeFiles(String name) async {
    final directory = Directory(p.join(_directory.path, name));
    if (await directory.exists()) await _removeDirectory(directory);
  }

  Future<int> _extractArchive(
    Stream<List<int>> contents,
    Directory destination,
    _ImportBudget budget,
  ) async {
    final source = File(p.join(destination.path, 'source.archive'));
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
    final pageCount = await ArchiveImporter.extract(
      source.path,
      destination.path,
      remainingPages: ArchiveImporter.maxPages - budget.pages,
      remainingBytes: ArchiveImporter.maxExtractedBytes - budget.bytes,
    );
    for (var index = 0; index < pageCount; index++) {
      budget.addPage();
      budget.addBytes(
        await File(p.join(destination.path, '$index.page')).length(),
      );
    }
    await source.delete();
    return pageCount;
  }

  Future<void> _discardImport(String id) async {
    await _removeFiles('$id.pending');
    await _removeFiles(id);
  }
}
