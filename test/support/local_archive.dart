import 'dart:typed_data';

import 'package:archive/archive.dart';

Uint8List comicZip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final file in files.entries) {
    archive.add(ArchiveFile.bytes(file.key, file.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Modify a central-directory field to exercise untrusted ZIP headers.
Uint8List editZipHeader(Uint8List bytes, int offset, int value) {
  final copy = Uint8List.fromList(bytes);
  final data = ByteData.sublistView(copy);
  for (var i = 0; i < copy.length - 46; i++) {
    if (data.getUint32(i, Endian.little) == 0x02014b50) {
      data.setUint32(i + offset, value, Endian.little);
      return copy;
    }
  }
  throw StateError('Missing central directory');
}
