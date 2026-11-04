import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:oho/data/services/local/archive.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/utils/natural_compare.dart';

enum LocalDirectoryImport { images, archives, chapterFolders }

/// Reads normalized page files, independent of how the comic was imported.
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

/// Private import files. The repository owns catalog publication and rollback.
class LocalComicFiles {
  LocalComicFiles(
    this.directory, {
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory;

  static const supportedExtensions = ArchiveImporter.supportedExtensions;
  static const maxArchiveBytes = 2 * 1024 * 1024 * 1024;
  final Directory directory;
  final Future<void> Function(Directory) _removeDirectory;

  Future<void> initialize(Set<String> ids) async {
    await directory.create(recursive: true);
    await for (final entry in directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
  }

  ChapterContent chapter(String comicId, ImportedChapterInfo chapter) =>
      LocalChapterFiles(
        title: chapter.title,
        directory: Directory(p.join(directory.path, comicId, chapter.id)),
        pageCount: chapter.pageCount,
      );

  Future<Directory> createStaging(String id) =>
      Directory(p.join(directory.path, '$id.pending')).create();
  Future<void> publish(Directory staging, String id) async {
    await staging.rename(p.join(directory.path, id));
  }

  static Future<void> _deleteDirectory(Directory directory) async {
    await directory.delete(recursive: true);
  }

  Future<void> remove(String name) async {
    final folder = Directory(p.join(directory.path, name));
    if (await folder.exists()) await _removeDirectory(folder);
  }

  Future<void> discard(String id) async {
    await remove('$id.pending');
    await remove(id);
  }

  Future<List<ImportedChapterInfo>> prepareArchive(
    String name,
    Stream<List<int>> contents,
    Directory staging,
  ) async {
    if (!_isArchive(name)) {
      throw const FormatException('请选择 ZIP/CBZ、RAR/CBR 或 7Z/CB7 文件');
    }
    final title = p.basenameWithoutExtension(name);

    final destination = await Directory(p.join(staging.path, 'main')).create();
    final count = await _extractArchive(contents, destination, _ImportBudget());
    return [ImportedChapterInfo(id: 'main', title: title, pageCount: count)];
  }

  Future<List<ImportedChapterInfo>> prepareDirectory(
    ImportEntry source,
    LocalDirectoryImport type,
    Directory staging,
  ) async {
    final title = source.name;

    final budget = _ImportBudget();
    final chapters = <ImportedChapterInfo>[];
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
        ImportedChapterInfo(id: id, title: name, pageCount: images.length),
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
              ImportedChapterInfo(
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
  }

  static String archiveTitle(String name) {
    if (!_isArchive(name)) {
      throw const FormatException('请选择 ZIP/CBZ、RAR/CBR 或 7Z/CB7 文件');
    }
    return p.basenameWithoutExtension(name);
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
        if (copied > maxArchiveBytes) {
          throw const FormatException('压缩包超过 2 GB');
        }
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
}
