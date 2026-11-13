import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late ImportCancellation cancellation;
  late ComicImportSession session;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('comic-import-test-');
    cancellation = ImportCancellation();
    session = await ComicImportSession.create(cancellation);
  });

  tearDown(() async {
    await session.close();
    await directory.delete(recursive: true);
  });

  List<int> zip(Map<String, List<int>> entries) {
    final archive = Archive();
    for (final entry in entries.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    return ZipEncoder().encode(archive);
  }

  Future<ImportEntry> archive(Map<String, List<int>> entries) =>
      session.archive('Book.cbz', Stream.value(zip(entries)));

  test(
    'preview naturally orders pages and warns about malformed metadata',
    () async {
      final root = await archive({
        '10.jpg': [10],
        '2.jpg': [2],
        '.hidden.jpg': [99],
        'ComicInfo.xml': 'not xml'.codeUnits,
      });
      final comic = (await session.inspect(root, multiple: false)).single;
      expect(comic.error, isNull);
      expect(comic.title, 'Book');
      expect(comic.pageCount, 2);
      expect(comic.chapters.single.images.map((entry) => entry.name), [
        '2.jpg',
        '10.jpg',
      ]);
      expect(comic.warnings, hasLength(1));
      final output = File(p.join(directory.path, 'page'));
      expect(
        await comic.chapters.single.images.first.writeTo(
          output.path,
          maxBytes: 1,
        ),
        1,
      );
      expect(await output.readAsBytes(), [2]);
    },
  );

  test(
    'nested chapter archives are readable without extracting the whole book',
    () async {
      final root = await archive({
        'Chapter 10.cbz': zip({
          '1.png': [10],
        }),
        'Chapter 2.cbz': zip({
          '1.png': [2],
        }),
      });
      final comic = (await session.inspect(root, multiple: false)).single;
      expect(comic.error, isNull);
      expect(comic.chapters.map((chapter) => chapter.title), [
        'Chapter 2',
        'Chapter 10',
      ]);
      final output = File(p.join(directory.path, 'page'));
      await comic.chapters.last.images.single.writeTo(output.path, maxBytes: 1);
      expect(await output.readAsBytes(), [10]);
    },
  );

  test(
    'preview is lazy; checksum failure removes the partial output',
    () async {
      final bytes = zip({
        '1.png': [1, 2, 3, 4],
      });
      final header = List.generate(bytes.length - 3, (index) => index)
          .firstWhere(
            (i) =>
                bytes[i] == 0x50 &&
                bytes[i + 1] == 0x4b &&
                bytes[i + 2] == 1 &&
                bytes[i + 3] == 2,
          );
      bytes[header + 16] ^= 1; // Corrupt the central directory's expected CRC.
      final root = await session.archive('Damaged.cbz', Stream.value(bytes));
      final comic = (await session.inspect(root, multiple: false)).single;
      expect(comic.error, isNull);
      final output = File(p.join(directory.path, 'partial'));
      await expectLater(
        comic.chapters.single.images.single.writeTo(output.path, maxBytes: 10),
        throwsFormatException,
      );
      expect(await output.exists(), isFalse);
    },
  );

  for (final name in [
    '../escape.jpg',
    '/absolute.jpg',
    'a/../escape.jpg',
    r'a\..\escape.jpg',
    'CON.jpg',
  ]) {
    test(
      'rejects unsafe archive path $name before offering an import',
      () async {
        final root = await archive({
          name: [1],
        });
        await expectLater(
          session.inspect(root, multiple: false),
          throwsFormatException,
        );
        expect(
          await File(p.join(directory.path, 'escape.jpg')).exists(),
          isFalse,
        );
      },
    );
  }

  test(
    'rejects case-colliding paths and remains usable for another archive',
    () async {
      final bad = await archive({
        '1.jpg': [1],
        '1.JPG': [2],
      });
      await expectLater(
        session.inspect(bad, multiple: false),
        throwsFormatException,
      );
      final good = await archive({
        '1.jpg': [3],
      });
      expect(
        (await session.inspect(good, multiple: false)).single.error,
        isNull,
      );
    },
  );

  test('one invalid comic does not hide valid comics in a batch', () async {
    final root = await archive({
      'Good/1.jpg': [1],
      'Bad/Chapter/Nested/1.jpg': [2],
    });
    final comics = await session.inspect(root, multiple: true);
    expect(comics.map((comic) => comic.title), ['Bad', 'Good']);
    expect(comics.first.error, isNotNull);
    expect(comics.last.error, isNull);
    expect(comics.last.pageCount, 1);
  });

  test(
    'cancellation propagates instead of becoming a per-comic error',
    () async {
      final root = await archive({
        '1.jpg': [1],
      });
      cancellation.cancelled = true;
      await expectLater(
        session.inspect(root, multiple: false),
        throwsA(isA<ImportCancelled>()),
      );
    },
  );

  test(
    'closing releases archive handles but preserves borrowed files',
    () async {
      final file = File(p.join(directory.path, 'book.cbz'));
      await file.writeAsBytes(
        zip({
          '1.jpg': [1],
        }),
      );
      final comic = (await session.inspect(
        ImportEntry(file.path, 'Book.cbz', isDirectory: false),
        multiple: false,
      )).single;
      await session.close();
      await session.close();
      await expectLater(
        comic.chapters.single.images.single.openRead().drain<void>(),
        throwsStateError,
      );
      expect(await file.exists(), isTrue);
      await file.delete();
    },
  );
}
