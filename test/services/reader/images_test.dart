import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_avif_platform_interface/flutter_avif_platform_interface.dart';
import 'package:flutter_avif_platform_interface/models/frame.pb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/services/downloads/images.dart';
import 'package:oho/services/reader/cache.dart';
import 'package:oho/services/reader/images.dart';
import 'package:oho/ui/shared/comic_cover.dart';

// Fixtures: 4x8 opaque red, encoded using cjxl -d 0 -e 1 (raw/container)
// and avifenc -l -s 10. No external executables are needed to run the tests.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _AvifDecoder avif;

  setUpAll(() {
    avif = _AvifDecoder();
    FlutterAvifPlatform.api = avif;
  });
  setUp(() {
    avif.requests.clear();
    avif.error = null;
    avif.frame = Frame(
      width: 4,
      height: 8,
      data: List.generate(4 * 8 * 4, (i) => [255, 0, 0, 255][i % 4]),
    );
  });
  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  Future<Uint8List> fixture(String name) =>
      File('test/fixtures/images/$name').readAsBytes();

  Future<void> expectRed(
    ui.Image image, {
    int width = 4,
    int height = 8,
  }) async {
    expect(image.width, width);
    expect(image.height, height);
    final pixels = (await image.toByteData())!.buffer.asUint8List();
    expect(
      pixels,
      List.generate(width * height * 4, (i) => [255, 0, 0, 255][i % 4]),
    );
  }

  for (final name in ['red.jxl', 'red-container.jxl', 'red.avif']) {
    test('Decodes $name by content, including typed-data slices', () async {
      final bytes = await fixture(name);
      final padded = Uint8List(bytes.length + 20)
        ..setRange(10, bytes.length + 10, bytes);
      final image = await decodeComicImage(
        Uint8List.sublistView(padded, 10, bytes.length + 10),
      );
      try {
        await expectRed(image);
      } finally {
        image.dispose();
      }
      expect(avif.requests.length, name.endsWith('avif') ? 1 : 0);
    });

    test('ReaderCache retains $name after global cache eviction', () async {
      final chapter = _ImageChapter(await fixture(name));
      final cache = ReaderCache(chapter);
      addTearDown(cache.dispose);
      await cache.load(0);
      expect(cache[0].error, isNull);
      await expectRed(cache[0].image!);
      final image = cache[0].image;
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      await cache.load(0);
      expect(cache[0].image, same(image));
      expect(chapter.reads, 1);
    });

    testWidgets('ComicCover renders $name through the shared decoder', (
      tester,
    ) async {
      final bytes = (await tester.runAsync(() => fixture(name)))!;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ComicCover.snapshot(
            AsyncSnapshot.withData(ConnectionState.done, bytes),
          ),
        ),
      );
      for (var attempt = 0; attempt < 50; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
        final pixels = find.byType(RawImage);
        if (pixels.evaluate().isNotEmpty &&
            tester.widget<RawImage>(pixels).image != null) {
          break;
        }
      }
      final image = tester.widget<RawImage>(find.byType(RawImage)).image;
      expect(image, isNotNull);
      await tester.runAsync(() => expectRed(image!));
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test(
      'Download validation accepts $name without caching decoded pages',
      () async {
        final count = PaintingBinding.instance.imageCache.currentSize;
        await validateDownloadedImage(await fixture(name));
        expect(PaintingBinding.instance.imageCache.currentSize, count);
      },
    );
  }

  test(
    'AVIF compatible brands are detected, but HEIC is not treated as AVIF',
    () async {
      final bytes = Uint8List.fromList([
        0,
        0,
        0,
        24,
        ...'ftyp'.codeUnits,
        ...'mif1'.codeUnits,
        0,
        0,
        0,
        0,
        ...'mif1'.codeUnits,
        ...'avif'.codeUnits,
      ]);
      final image = await decodeComicImage(bytes);
      image.dispose();
      expect(avif.requests, hasLength(1));
      final heic = Uint8List.fromList(bytes)
        ..setRange(20, 24, 'heic'.codeUnits);
      expect(comicImageProvider(heic), isA<MemoryImage>());
      expect(avif.requests, hasLength(1));
    },
  );

  test(
    'AVIF errors and invalid pixel data propagate instead of hanging',
    () async {
      final bytes = await fixture('red.avif');
      avif.error = const FormatException('decode failed');
      await expectLater(decodeComicImage(bytes), throwsFormatException);
      await expectLater(validateDownloadedImage(bytes), throwsFormatException);
      avif.error = null;
      avif.frame = Frame(width: 4, height: 8, data: [1]);
      await expectLater(decodeComicImage(bytes), throwsFormatException);
    },
  );

  test('Invalid JXL and non-image download bodies are rejected', () async {
    for (final bytes in [
      Uint8List.fromList([0xff, 0x0a, 0]),
      Uint8List.fromList('<html>not an image</html>'.codeUnits),
      Uint8List(0),
    ]) {
      await expectLater(validateDownloadedImage(bytes), throwsA(anything));
    }
  });

  test(
    'Decoders honor thumbnail width and keep full page size separate',
    () async {
      for (final name in ['red.jxl', 'red.avif']) {
        final bytes = await fixture(name);
        final thumbnail = await decodeComicImage(bytes, targetWidth: 2);
        try {
          await expectRed(thumbnail, width: 2, height: 4);
        } finally {
          thumbnail.dispose();
        }
        expect(
          comicImageProvider(bytes, cacheWidth: 2),
          isNot(equals(comicImageProvider(bytes))),
        );
      }
    },
  );
}

class _ImageChapter implements ReadingChapter {
  _ImageChapter(this.bytes);
  final Uint8List bytes;
  int reads = 0;
  @override
  String get title => 'Image format test';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async {
    reads++;
    return bytes;
  }
}

// The platform seam supplies decoded pixels; AVIF native registration is an
// application/plugin responsibility, not required for cross-platform unit tests.
class _AvifDecoder implements FlutterAvif {
  final requests = <Uint8List>[];
  Object? error;
  Frame frame = Frame(
    width: 4,
    height: 8,
    data: List.generate(4 * 8 * 4, (i) => [255, 0, 0, 255][i % 4]),
  );
  @override
  Future<Frame> decodeSingleFrameImage({required Uint8List avifBytes}) async {
    requests.add(avifBytes);
    if (error != null) throw error!;
    return frame;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
