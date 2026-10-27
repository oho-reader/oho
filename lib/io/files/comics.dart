import 'dart:io';

import 'package:path/path.dart' as p;

import '../../content/reading_chapter.dart';
import '../archives/zip.dart';

/// Private files only. The local module decides when records become visible.
class ComicStorage {
  ComicStorage(this._directory);
  final Directory _directory;

  static const maxArchiveBytes = 2 * 1024 * 1024 * 1024;

  Future<void> initialize(Set<String> retainedIds) async {
    await _directory.create(recursive: true);
    // Also finishes cleanup after a process stops between DB and file deletion.
    await for (final entry in _directory.list(followLinks: false)) {
      if (!retainedIds.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
  }

  ReadingChapter chapter({
    required String id,
    required String title,
    required int pageCount,
  }) => ZipChapter(
    title: title,
    directory: p.join(_directory.path, id),
    pageCount: pageCount,
  );

  Future<void> _deleteDirectory(String name) async {
    final directory = Directory(p.join(_directory.path, name));
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<void> delete(String id) => _deleteDirectory(id);

  /// Streams the source into a staging directory, extracts, then publishes files.
  Future<int> stageArchive(String id, Stream<List<int>> contents) async {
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
    final pageCount = await ZipChapter.extract(source.path, staging.path);
    await source.delete();
    await staging.rename(p.join(_directory.path, id));
    return pageCount;
  }

  Future<void> discardImport(String id) async {
    await _deleteDirectory('$id.pending');
    await _deleteDirectory(id);
  }
}
