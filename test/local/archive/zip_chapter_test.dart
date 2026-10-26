import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/local/archive/zip_chapter.dart';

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
    return ZipChapter.extract(source.path, pages.path);
  }

  test(
    'Recursively sorts image paths naturally and reads persisted pages',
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
      final chapter = ZipChapter(
        title: '漫画',
        directory: pages.path,
        pageCount: count,
      );
      expect(count, 4);
      expect(chapter.title, '漫画');
      await source.delete();
      for (var i = 0; i < count; i++) {
        expect(await chapter.readPage(i), [i + 1]);
      }
      await expectLater(chapter.readPage(-1), throwsRangeError);
      await expectLater(chapter.readPage(count), throwsRangeError);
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
      editZipHeader(bytes, 24, ZipChapter.maxImageBytes + 1),
      editZipHeader(bytes, 16, 12345),
    ]) {
      await expectLater(extract(modified), throwsFormatException);
    }
  });

  test('Rejects more than the supported number of images', () async {
    final bytes = comicZip({
      for (var i = 0; i <= ZipChapter.maxPages; i++) '$i.jpg': [1],
    });
    await expectLater(extract(bytes), throwsFormatException);
  });
}
