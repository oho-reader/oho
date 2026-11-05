import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:oho/data/services/local/archive.dart';
import 'package:oho/data/services/local/comic_info.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic_metadata.dart';
import 'package:oho/domain/imported_comic.dart';

class ComicExportWorkspace {
  ComicExportWorkspace._(this.directory);
  final Directory directory;
  Future<void>? _closing;
  static Future<ComicExportWorkspace> create() async {
    final root = await Directory(
      p.join((await getTemporaryDirectory()).path, 'comic_exports'),
    ).create(recursive: true);
    await for (final entry in root.list(followLinks: false)) {
      if ((await entry.stat()).modified.isBefore(
        DateTime.now().subtract(const Duration(days: 1)),
      )) {
        await entry.delete(recursive: true);
      }
    }
    return ComicExportWorkspace._(await root.createTemp('export-'));
  }

  Future<void> close({bool retainForSharing = false}) =>
      _closing ??= _close(retainForSharing);
  Future<void> _close(bool retainForSharing) async {
    if (!retainForSharing && await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}

class ComicArchiveWriter {
  static Future<void> write(
    File output, {
    required String title,
    required ComicMetadata metadata,
    required List<ImportedChapterInfo> chapters,
    required Future<ChapterContent> Function(String) loadChapter,
    required ImportCancellation cancellation,
  }) async {
    final encoder = ZipFileEncoder();
    encoder.create(output.path, level: 0);
    var bytes = 0;
    var pages = 0;
    try {
      void text(String name, String value) {
        final encoded = utf8.encode(value);
        if (encoded.length > ComicInfo.maxBytes) {
          throw const FormatException('漫画元数据超过 1 MB');
        }
        encoder.addArchiveFile(ArchiveFile(name, encoded.length, encoded));
      }

      text('ComicInfo.xml', ComicInfo.encode(metadata, title));
      text(
        'oho-comic.json',
        jsonEncode({
          'type': 'oho-comic',
          'metadata': metadata.toJson(),
          'chapters': chapters
              .map(
                (c) => {'id': c.id, 'title': c.title, 'pageCount': c.pageCount},
              )
              .toList(),
        }),
      );
      for (var i = 0; i < chapters.length; i++) {
        final chapter = chapters[i];
        cancellation.check();
        final content = await loadChapter(chapter.id);
        if (content.pageCount != chapter.pageCount) {
          throw const FormatException('章节页数发生变化');
        }
        for (var page = 0; page < chapter.pageCount; page++) {
          cancellation.check();
          final data = await content.readPage(page);
          pages++;
          bytes += data.length;
          if (data.isEmpty ||
              data.length > ArchiveImporter.maxImageBytes ||
              pages > ArchiveImporter.maxPages ||
              bytes > ArchiveImporter.maxExtractedBytes - 4 * 1024 * 1024) {
            throw const FormatException('漫画超过导入支持的大小或页数限制');
          }
          final prefix = chapters.length == 1
              ? ''
              : '${(i + 1).toString().padLeft(5, '0')}/';
          final name =
              '$prefix${(page + 1).toString().padLeft(5, '0')}${_extension(data)}';
          encoder.addArchiveFile(ArchiveFile(name, data.length, data));
          // Yield between pages so cancellation and progress can be delivered.
          await Future<void>.delayed(Duration.zero);
        }
      }
    } finally {
      await encoder.close();
    }
  }

  static String _extension(Uint8List bytes) {
    bool starts(List<int> signature, [int offset = 0]) =>
        bytes.length >= signature.length + offset &&
        signature.indexed.every((pair) => bytes[offset + pair.$1] == pair.$2);
    if (starts([0xff, 0xd8, 0xff])) return '.jpg';
    if (starts([0x89, 0x50, 0x4e, 0x47])) return '.png';
    if (starts([0x47, 0x49, 0x46, 0x38])) return '.gif';
    if (starts([0x52, 0x49, 0x46, 0x46]) &&
        starts([0x57, 0x45, 0x42, 0x50], 8)) {
      return '.webp';
    }
    if (starts([0x42, 0x4d])) return '.bmp';
    if (starts([0xff, 0x0a]) || starts([0, 0, 0, 12, 0x4a, 0x58, 0x4c, 0x20])) {
      return '.jxl';
    }
    if (starts([0x66, 0x74, 0x79, 0x70], 4)) return '.avif';
    throw const FormatException('图片格式无法识别');
  }
}
