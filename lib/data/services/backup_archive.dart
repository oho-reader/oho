import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

class BackupArchive {
  static const maxBytes = 32 * 1024 * 1024;

  static Uint8List encode(Map<String, Object?> data) {
    final bytes = utf8.encode(jsonEncode(data));
    if (bytes.length > maxBytes) throw const FormatException('备份超过 32 MB');
    return Uint8List.fromList(
      ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('backup.json', bytes.length, bytes)),
      ),
    );
  }

  static Map<String, dynamic> decode(List<int> bytes) {
    if (bytes.length > maxBytes) throw const FormatException('备份文件超过 32 MB');
    final stream = InputMemoryStream(bytes);
    try {
      final zip = ZipDirectory()..read(stream);
      if (zip.fileHeaders.length != 1) throw const FormatException('无效的备份容器');
      final header = zip.fileHeaders.single;
      if (header.filename != 'backup.json' ||
          header.uncompressedSize > maxBytes ||
          header.uncompressedSize <= 0 ||
          header.generalPurposeBitFlag & 1 != 0 ||
          (header.file?.flags ?? 0) & 1 != 0) {
        throw const FormatException('无效的备份文件');
      }
      final file = header.file;
      if (file == null || file.uncompressedSize != header.uncompressedSize) {
        throw const FormatException('备份已损坏');
      }
      final content = file.getStream().toUint8List();
      if (content.length != header.uncompressedSize ||
          getCrc32(content) != header.crc32) {
        throw const FormatException('备份校验失败');
      }
      return jsonDecode(utf8.decode(content)) as Map<String, dynamic>;
    } finally {
      stream.closeSync();
    }
  }
}
