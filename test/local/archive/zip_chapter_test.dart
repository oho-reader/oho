import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/local/archive/zip_chapter.dart';

Uint8List zip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final file in files.entries) {
    archive.add(ArchiveFile.bytes(file.key, file.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ZIP/CBZ naturally sorts root images and ignores nested files',
    () async {
      final chapter = await ZipChapter.open(
        'chapter.CBZ',
        zip({
          '10.jpg': [4],
          '3.jpeg': [3],
          '2.PNG': [2],
          '.1.webp': [1],
          'nested/1.jpg': [99],
          'nested/deeper/2.png': [99],
          'nested\\3.jpg': [99],
          'notes.txt': [99],
          'png': [99],
        }),
      );
      expect(chapter.title, 'chapter.CBZ');
      expect(chapter.pageCount, 4);
      for (var i = 0; i < chapter.pageCount; i++) {
        expect(await chapter.readPage(i), [i + 1]);
      }
      final first = await chapter.readPage(0);
      expect(first, [1]);
      expect(
        identical(await chapter.readPage(0), first),
        isTrue,
        reason: 'ZIP pages must be extracted once during opening.',
      );
      await expectLater(chapter.readPage(-1), throwsRangeError);
      await expectLater(chapter.readPage(4), throwsRangeError);
    },
  );

  test(
    'empty or non-image archives and invalid data fail explicitly',
    () async {
      for (final bytes in [
        zip({}),
        zip({
          'notes.txt': [1],
        }),
        zip({
          'nested/1.jpg': [1],
        }),
        Uint8List.fromList([1, 2, 3]),
      ]) {
        await expectLater(
          ZipChapter.open('empty.zip', bytes),
          throwsFormatException,
        );
      }
      await expectLater(
        ZipChapter.open(
          'chapter.pdf',
          zip({
            '1.png': [1],
          }),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'an empty image remains a failed page without blocking other pages',
    () async {
      final chapter = await ZipChapter.open(
        'chapter.zip',
        zip({
          '1.jpg': [],
          '2.jpg': [2],
        }),
      );
      expect(chapter.pageCount, 2);
      await expectLater(chapter.readPage(0), throwsFormatException);
      expect(await chapter.readPage(1), [2]);
    },
  );
}
