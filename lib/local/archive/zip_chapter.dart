import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../../content/reading_chapter.dart';

/// A temporary chapter of root-level images. Directories and their contents
/// are ignored. Nothing is extracted to disk or persisted.
class ZipChapter implements ReadingChapter {
  ZipChapter._(this.title, this._pages);

  static const maxArchiveBytes = 256 * 1024 * 1024;
  static const _maxImageBytes = 64 * 1024 * 1024;
  static const _extensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};

  @override
  final String title;
  final List<_ZipPage> _pages;

  static Future<ZipChapter> open(String name, Uint8List bytes) {
    return compute(_decode, (name, bytes));
  }

  static ZipChapter _decode((String, Uint8List) input) {
    final (name, bytes) = input;
    if (!RegExp(r'\.(zip|cbz)$', caseSensitive: false).hasMatch(name)) {
      throw const FormatException('请选择 ZIP 或 CBZ 文件');
    }
    if (bytes.length > maxArchiveBytes) {
      throw const FormatException('测试入口暂不支持超过 256 MB 的压缩包');
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw FormatException('无法打开压缩包，文件可能已损坏或加密：$error');
    }
    final images = archive.files.where((file) {
      final path = file.name.replaceAll('\\', '/');
      final dot = path.lastIndexOf('.');
      return file.isFile &&
          !file.isSymbolicLink &&
          !path.contains('/') &&
          dot >= 0 &&
          _extensions.contains(path.substring(dot + 1).toLowerCase());
    }).toList()..sort((a, b) => _naturalCompare(a.name, b.name));
    if (images.isEmpty) {
      throw const FormatException('压缩包根目录中没有可读取的图片（JPG、PNG、WebP、GIF、BMP）');
    }
    // Extract and verify once during opening, not while the user is paging.
    // On mobile this runs in the same worker as ZIP parsing. The compressed
    // archive is then released; the chapter retains only page bytes/errors.
    return ZipChapter._(name, [for (final image in images) _extract(image)]);
  }

  @override
  int get pageCount => _pages.length;

  @override
  Future<Uint8List> readPage(int index) async {
    RangeError.checkValidIndex(index, _pages);
    final page = _pages[index];
    if (page.error != null) throw page.error!;
    return page.bytes!;
  }

  static _ZipPage _extract(ArchiveFile image) {
    try {
      if (image.size > _maxImageBytes) {
        throw const FormatException('单张图片超过 64 MB，无法在测试阅读器中加载');
      }
      final bytes = image.rawContent?.getStream().toUint8List();
      if (bytes == null || bytes.isEmpty) {
        throw FormatException('图片为空：${image.name}');
      }
      if (bytes.length != image.size ||
          (image.crc32 != null && getCrc32(bytes) != image.crc32)) {
        throw FormatException('图片数据损坏：${image.name}');
      }
      return _ZipPage(bytes, null);
    } catch (error) {
      return _ZipPage(null, FormatException('无法读取 ${image.name}：$error'));
    }
  }
}

class _ZipPage {
  const _ZipPage(this.bytes, this.error);

  final Uint8List? bytes;
  final FormatException? error;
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
