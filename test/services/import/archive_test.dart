import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/import/archive.dart';

import '../../support/local_archive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File source;
  late Directory pages;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_zip_');
    source = File('${directory.path}/source.cbz');
    pages = await Directory('${directory.path}/pages').create();
  });
  tearDown(() => directory.delete(recursive: true));

  Future<int> extract(Uint8List bytes) async {
    await source.writeAsBytes(bytes);
    return ArchiveImporter.extract(source.path, pages.path);
  }

  test(
    'Recursively sorts image paths naturally and writes normalized page files',
    () async {
      final count = await extract(
        comicZip({
          'chapter10/1.jpg': [4],
          'chapter2/10.PNG': [3],
          'chapter2/2.jpeg': [2],
          'chapter2\\1.webp': [1],
          'notes.txt': [99],
          'png': [99],
        }),
      );
      expect(count, 4);
      await source.delete();
      expect(await pages.list().length, count);
      for (var i = 0; i < count; i++) {
        expect(await File('${pages.path}/$i.page').readAsBytes(), [i + 1]);
      }
    },
  );

  test('Empty, non-image, corrupt and unsafe archives fail', () async {
    for (final bytes in [
      comicZip({}),
      comicZip({
        'notes.txt': [1],
      }),
      comicZip({'1.jpg': []}),
      comicZip({
        '../escape.jpg': [1],
      }),
      comicZip({
        '/absolute.jpg': [1],
      }),
      comicZip({
        'C:\\escape.jpg': [1],
      }),
      Uint8List.fromList([1, 2, 3]),
    ]) {
      await expectLater(extract(bytes), throwsFormatException);
    }
    expect(await File('${directory.path}/escape.jpg').exists(), isFalse);
  });

  test('Rejects encrypted, oversized and CRC-damaged image headers', () async {
    final bytes = comicZip({
      '1.jpg': [1, 2, 3],
    });
    for (final modified in [
      editZipHeader(bytes, 8, 1),
      editZipHeader(bytes, 24, ArchiveImporter.maxImageBytes + 1),
      editZipHeader(bytes, 16, 12345),
    ]) {
      await expectLater(extract(modified), throwsFormatException);
    }
  });

  test('Rejects more than the supported number of images', () async {
    final bytes = comicZip({
      for (var i = 0; i <= ArchiveImporter.maxPages; i++) '$i.jpg': [1],
    });
    await expectLater(extract(bytes), throwsFormatException);
  });
}
