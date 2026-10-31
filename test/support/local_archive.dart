import 'dart:typed_data';

import 'package:archive/archive.dart';

Uint8List comicZip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final file in files.entries) {
    archive.add(ArchiveFile.bytes(file.key, file.value));
  }
  return ZipEncoder().encodeBytes(archive);
}
