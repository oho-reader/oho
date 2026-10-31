import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koni_archive/io.dart' as koni;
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
    'ZIP, RAR and 7z import AVIF/JXL images with mixed-case extensions',
    () async {
      final avif = await File('test/fixtures/images/red.avif').readAsBytes();
      final jxl = await File('test/fixtures/images/red.jxl').readAsBytes();
      final zip = comicZip({'1.AVIF': avif, '2.jxl': jxl});
      final writer = await koni.createArchiveFile(
        source.path,
        format: const koni.SevenZWriteFormat(),
      );
      try {
        await writer.addBytes(koni.ArchiveEntrySpec(path: '1.AVIF'), avif);
        await writer.addBytes(koni.ArchiveEntrySpec(path: '2.jxl'), jxl);
      } finally {
        await writer.close();
      }
      final sevenZ = await source.readAsBytes();
      final rar = await File('test/fixtures/archives/modern-images.cbr')
          .readAsBytes();
      for (final bytes in [zip, rar, sevenZ]) {
        expect(await extract(bytes), 2);
        expect(await File('${pages.path}/0.page').readAsBytes(), avif);
        expect(await File('${pages.path}/1.page').readAsBytes(), jxl);
      }
    },
  );

  // Checked-in fixtures were created with RAR 6.24 (-ma4/-ma5 -m5,
  // -s for solid) and 7-Zip (-m0=lzma/-m0=lzma2 -ms=on/off).
  // They contain chapter2/{2.jpg,10.PNG}, chapter10/1.webp and notes.txt.
  // Image bytes are 4096 repetitions of 1, 2 and 3 in natural path order.
  // Encrypted variants use -psecret; header variants also use -hp/-mhe=on.
  // Tests require neither external executables nor a native archive library.
  for (final fixture in [
    'rar4.cbr',
    'rar5-solid.cbr',
    'lzma.cb7',
    'lzma2-solid.cb7',
  ]) {
    test(
      'Extracts compressed $fixture by magic, sorted and normalized',
      () async {
        final count = await extract(
          await File('test/fixtures/archives/$fixture').readAsBytes(),
        );
        expect(count, 3);
        await source.delete();
        expect(await pages.list().length, count);
        for (var index = 0; index < count; index++) {
          expect(
            await File('${pages.path}/$index.page').readAsBytes(),
            List.filled(4096, index + 1),
          );
        }
      },
    );

    test('Rejects truncated $fixture', () async {
      final bytes = await File('test/fixtures/archives/$fixture').readAsBytes();
      await expectLater(
        extract(bytes.sublist(0, bytes.length ~/ 2)),
        throwsFormatException,
      );
    });
  }

  for (final fixture in [
    'encrypted.cbr',
    'encrypted-headers.cbr',
    'encrypted.cb7',
    'encrypted-headers.cb7',
  ]) {
    test('Rejects $fixture without publishing pages', () async {
      await expectLater(
        extract(await File('test/fixtures/archives/$fixture').readAsBytes()),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('加密'),
          ),
        ),
      );
      expect(await pages.list().length, 0);
    });
  }

  test('Rejects empty, non-image and zero-length-image 7z archives', () async {
    for (final files in <Map<String, List<int>>>[
      {},
      {
        'notes.txt': [1],
      },
      {'1.jpg': []},
    ]) {
      final writer = await koni.createArchiveFile(
        source.path,
        format: const koni.SevenZWriteFormat(),
      );
      try {
        for (final entry in files.entries) {
          await writer.addBytes(
            koni.ArchiveEntrySpec(path: entry.key),
            Uint8List.fromList(entry.value),
          );
        }
      } finally {
        await writer.close();
      }
      await expectLater(
        ArchiveImporter.extract(source.path, pages.path),
        throwsFormatException,
      );
    }
  });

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
