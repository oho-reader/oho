import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/content/reading_chapter.dart';
import 'package:oho/reader/loading/chapter_cache.dart';

class TestChapter implements ReadingChapter {
  TestChapter({this.pageCount = 6, this.read});

  @override
  final int pageCount;
  final Future<Uint8List> Function(int index, int attempt)? read;
  final reads = <int, int>{};

  @override
  String get title => 'Cache test';

  @override
  Future<Uint8List> readPage(int index) {
    final attempt = reads.update(
      index,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
    return read?.call(index, attempt) ??
        Future.value(Uint8List.fromList([index]));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image fixture;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    fixture = await picture.toImage(4, 8);
    picture.dispose();
  });
  tearDownAll(() => fixture.dispose());

  test(
    'whole chapter is retained without repeated reads or decoding',
    () async {
      final source = TestChapter();
      var decodes = 0;
      final cache = ChapterCache(
        source,
        decode: (bytes) async {
          decodes++;
          return fixture.clone();
        },
      );
      addTearDown(cache.dispose);
      await cache.prepare();
      final images = [
        for (var index = 0; index < source.pageCount; index++)
          cache[index].image,
      ];
      expect(cache.completed, source.pageCount);
      expect(images, everyElement(isNotNull));
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      for (var cycle = 0; cycle < 20; cycle++) {
        for (var index = source.pageCount - 1; index >= 0; index--) {
          await cache.load(index);
          expect(identical(cache[index].image, images[index]), isTrue);
          expect(cache[index].image!.width, 4);
          expect(cache[index].image!.height, 8);
        }
      }
      expect(source.reads.values, everyElement(1));
      expect(decodes, source.pageCount);
    },
  );

  test('real decoded chapter has no work on warm revisits after global eviction', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(Colors.white, BlendMode.src);
    for (var row = 0; row < 128; row++) {
      canvas.drawRect(
        Rect.fromLTWH(0, row * 8, 768, 4),
        Paint()..color = row.isEven ? Colors.black : Colors.blue,
      );
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(768, 1024);
    final encoded = (await image.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
    final source = TestChapter(
      pageCount: 8,
      read: (index, attempt) async {
        return Uint8List.fromList(encoded);
      },
    );
    final cache = ChapterCache(source);
    addTearDown(cache.dispose);
    final preparation = Stopwatch()..start();
    await cache.prepare();
    preparation.stop();
    final frames = [for (var index = 0; index < 8; index++) cache[index].image];
    expect(frames, everyElement(isNotNull));
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    final revisits = Stopwatch()..start();
    for (var cycle = 0; cycle < 100; cycle++) {
      for (var index = 7; index >= 0; index--) {
        await cache.load(index);
        expect(identical(cache[index].image, frames[index]), isTrue);
        expect(cache[index].image!.width, 768);
        expect(cache[index].image!.height, 1024);
      }
    }
    revisits.stop();
    expect(source.reads.values, everyElement(1));
    // Diagnostic timings are informational, not hardware-sensitive assertions.
    debugPrint(
      '[cache-perf] 8 x 768x1024: prepare ${preparation.elapsedMilliseconds} ms; '
      '800 warm revisits ${revisits.elapsedMilliseconds} ms; additional reads/decodes: 0',
    );
  });

  test(
    'prefetch count is configurable without evicting previous pages',
    () async {
      final source = TestChapter();
      final cache = ChapterCache(
        source,
        ahead: 2,
        decode: (_) async => fixture.clone(),
      );
      addTearDown(cache.dispose);
      cache.focus(2);
      await Future.wait([cache.load(2), cache.load(3), cache.load(4)]);
      expect(source.reads.keys.toSet(), {2, 3, 4});
      cache.setAhead(0, from: 0);
      await cache.load(0);
      expect(source.reads.keys.toSet(), {0, 2, 3, 4});
      cache.setAhead(1, from: 0);
      await cache.load(1);
      expect(source.reads.keys.toSet(), {0, 1, 2, 3, 4});
      expect(source.reads.values, everyElement(1));
      expect(cache[4].image, isNotNull);
      expect(() => cache.setAhead(-1, from: 0), throwsArgumentError);
    },
  );

  test('concurrent requests share one task and only explicit retries reload errors', () async {
    final source = TestChapter(
      read: (index, attempt) async {
        if (attempt == 1) throw StateError('offline');
        return Uint8List.fromList([index]);
      },
    );
    final cache = ChapterCache(source, decode: (_) async => fixture.clone());
    addTearDown(cache.dispose);
    final first = cache.load(0);
    final second = cache.load(0);
    expect(identical(first, second), isTrue);
    await Future.wait([first, second]);
    expect(cache[0].error, isA<StateError>());
    await cache.load(0);
    expect(source.reads[0], 1);
    await cache.retry(0);
    expect(source.reads[0], 2);
    expect(cache[0].image, isNotNull);
    expect(cache[0].error, isNull);
    await cache.retry(0);
    expect(source.reads[0], 2);
  });

  test(
    'visible page is prioritized and background loading is bounded',
    () async {
      final gates = [Completer<Uint8List>(), Completer<Uint8List>()];
      final order = <int>[];
      final source = TestChapter(
        read: (index, attempt) {
          order.add(index);
          if (index < 2) return gates[index].future;
          return Future.value(Uint8List.fromList([index]));
        },
      );
      final cache = ChapterCache(
        source,
        ahead: 4,
        decode: (_) async => fixture.clone(),
      );
      addTearDown(cache.dispose);
      cache.focus(0);
      await Future<void>.delayed(Duration.zero);
      expect(order, [0, 1]);
      final visible = cache.load(5);
      gates[0].complete(Uint8List.fromList([0]));
      gates[1].complete(Uint8List.fromList([1]));
      await visible;
      expect(order.take(3), [0, 1, 5]);
      await cache.prepare();
      expect(source.reads.values, everyElement(1));
    },
  );

  test(
    'disposing a session completes pending work without loading queued pages',
    () async {
      final read = Completer<Uint8List>();
      final entered = Completer<void>();
      final source = TestChapter(
        read: (index, attempt) {
          if (!entered.isCompleted) entered.complete();
          return read.future;
        },
      );
      var decodes = 0;
      final cache = ChapterCache(
        source,
        decode: (_) async {
          decodes++;
          return fixture.clone();
        },
      );
      final pending = cache.prepare();
      await entered.future;
      cache.dispose();
      await pending;
      read.complete(Uint8List.fromList([1]));
      await Future<void>.delayed(Duration.zero);
      expect(source.reads.length, lessThanOrEqualTo(2));
      expect(decodes, 0);
    },
  );
}
