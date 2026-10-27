import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../content/reading_chapter.dart';

/// A persisted single-chapter comic. Only requested pages are read into memory.
class ZipChapter implements ReadingChapter {
  const ZipChapter({
    required this.title,
    required this.directory,
    required this.pageCount,
  });

  static const maxPages = 10000;
  static const maxImageBytes = 64 * 1024 * 1024;
  static const maxExtractedBytes = 2 * 1024 * 1024 * 1024;
  static const _extensions = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};

  @override
  final String title;
  final String directory;
  @override
  final int pageCount;

  File pageFile(int index) {
    RangeError.checkValueInInterval(index, 0, pageCount - 1, 'index');
    return File(p.join(directory, '$index.page'));
  }

  @override
  Future<Uint8List> readPage(int index) async => pageFile(index).readAsBytes();

  /// Extracts in a worker, returning only the page count, not the image bytes.
  static Future<int> extract(String source, String destination) =>
      compute(_extract, (source, destination));

  static int _extract((String, String) input) {
    final (source, destination) = input;
    final stream = InputFileStream(source);
    try {
      // Read headers directly: ZipDecoder would decompress symbolic links
      // before the caller has an opportunity to enforce size limits.
      final zip = ZipDirectory()..read(stream);
      if (zip.fileHeaders.length > maxPages * 2) {
        throw const FormatException('压缩包条目过多，最多支持 20000 个条目');
      }
      final images = <ZipFileHeader>[];
      var total = 0;
      for (final header in zip.fileHeaders) {
        if (header.generalPurposeBitFlag & 1 != 0 ||
            (header.file?.flags ?? 0) & 1 != 0) {
          throw const FormatException('暂不支持加密的压缩包');
        }
        final name = header.filename.replaceAll('\\', '/');
        final mode = (header.externalFileAttributes >> 16) & 0xf000;
        if (name.endsWith('/') || mode == 0xa000 || mode == 0x4000) {
          continue;
        }
        if (!_extensions.contains(p.posix.extension(name).toLowerCase())) {
          continue;
        }
        if (name.startsWith('/') ||
            name.contains('\u0000') ||
            name.split('/').contains('..') ||
            RegExp(r'^[a-zA-Z]:').hasMatch(name)) {
          throw const FormatException('压缩包包含不安全的图片路径');
        }
        final size = header.uncompressedSize;
        if (size <= 0 || size > maxImageBytes) {
          throw FormatException('图片为空或超过 64 MB：$name');
        }
        total += size;
        if (total > maxExtractedBytes) {
          throw const FormatException('图片解压总量超过 2 GB');
        }
        images.add(header);
        if (images.length > maxPages) {
          throw const FormatException('图片数量超过 10000 张');
        }
      }
      if (images.isEmpty) {
        throw const FormatException('压缩包中没有可读取的图片');
      }
      images.sort(
        (a, b) => _naturalCompare(
          a.filename.replaceAll('\\', '/'),
          b.filename.replaceAll('\\', '/'),
        ),
      );
      for (var index = 0; index < images.length; index++) {
        final header = images[index];
        final file = header.file;
        if (file == null || file.uncompressedSize != header.uncompressedSize) {
          throw FormatException('图片数据损坏：${header.filename}');
        }
        // archive bounds actual decompression by uncompressedSize. At most
        // one image (64 MB) is held here; no archive paths are used on disk.
        final bytes = file.getStream().toUint8List();
        if (bytes.length != header.uncompressedSize ||
            getCrc32(bytes) != header.crc32) {
          throw FormatException('图片数据损坏：${header.filename}');
        }
        File(p.join(destination, '$index.page'))
            .writeAsBytesSync(bytes, flush: true);
      }
      return images.length;
    } on FileSystemException {
      rethrow;
    } on FormatException {
      rethrow;
    } catch (error) {
      throw FormatException('无法解压，文件可能已损坏或格式不受支持：$error');
    } finally {
      stream.closeSync();
    }
  }
}

int _naturalCompare(String a, String b) {
  final chunks = RegExp(r'\d+|\D+');
  final left = chunks.allMatches(a.toLowerCase()).toList();
  final right = chunks.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i][0]!;
    final y = right[i][0]!;
    final nx = BigInt.tryParse(x);
    final ny = BigInt.tryParse(y);
    final result = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
    if (result != 0) return result;
  }
  final lengthOrder = left.length.compareTo(right.length);
  return lengthOrder != 0 ? lengthOrder : a.compareTo(b);
}
