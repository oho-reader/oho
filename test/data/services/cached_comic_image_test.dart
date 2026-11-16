import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:oho/data/services/images/cached_comic_image.dart';

Uint8List _png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

Future<({int width, int height, bool synchronous})> _resolve(
  CachedComicImage provider,
) {
  final result = Completer<({int width, int height, bool synchronous})>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, synchronous) {
      final dimensions = (
        width: info.image.width,
        height: info.image.height,
        synchronous: synchronous,
      );
      info.dispose();
      stream.removeListener(listener);
      result.complete(dimensions);
    },
    onError: (Object error, StackTrace? stack) {
      stream.removeListener(listener);
      result.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return result.future;
}

void main() {
  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets(
    'stable keys reuse decoded thumbnails synchronously without rereading',
    (tester) async {
      await tester.runAsync(() async {
        final key = Object();
        final bytes = _png(40, 80);
        var reads = 0;
        CachedComicImage create() => CachedComicImage(
          cacheKey: key,
          thumbnail: true,
          read: () async {
            reads++;
            // Match disk reads, which return a fresh byte object each time.
            return Uint8List.fromList(bytes);
          },
        );
        await _resolve(create());
        final cached = await _resolve(create());
        expect(reads, 1);
        expect(cached.synchronous, isTrue);
        expect((cached.width, cached.height), (40, 80));
      });
    },
  );

  testWidgets(
    'pending loads deduplicate and thumbnails do not replace originals',
    (tester) async {
      await tester.runAsync(() async {
        final key = Object();
        final bytes = _png(800, 1600);
        var reads = 0;
        final gate = Completer<void>();
        Future<Uint8List> read() async {
          reads++;
          await gate.future;
          return bytes;
        }

        final thumbnail = CachedComicImage(
          cacheKey: key,
          read: read,
          thumbnail: true,
        );
        final first = _resolve(thumbnail);
        final second = _resolve(
          CachedComicImage(cacheKey: key, read: read, thumbnail: true),
        );
        expect(reads, 1);
        gate.complete();
        final results = await Future.wait([first, second]);
        for (final result in results) {
          expect((result.width, result.height), (384, 768));
        }
        final original = await _resolve(
          CachedComicImage(cacheKey: key, read: read),
        );
        expect((original.width, original.height), (800, 1600));
        expect(reads, 2);
      });
    },
  );

  testWidgets(
    'tall thumbnails are height bounded and small images are not upscaled',
    (tester) async {
      await tester.runAsync(() async {
        final tall = await _resolve(
          CachedComicImage(
            cacheKey: Object(),
            thumbnail: true,
            read: () async => _png(64, 8192),
          ),
        );
        expect((tall.width, tall.height), (16, 2048));
        final small = await _resolve(
          CachedComicImage(
            cacheKey: Object(),
            thumbnail: true,
            read: () async => _png(20, 30),
          ),
        );
        expect((small.width, small.height), (20, 30));
      });
    },
  );

  testWidgets(
    'decoded cache honors its byte budget and evicted images can reload',
    (tester) async {
      await tester.runAsync(() async {
        final cache = PaintingBinding.instance.imageCache;
        final oldBudget = cache.maximumSizeBytes;
        cache.clear();
        cache.maximumSizeBytes = 40 * 80 * 4;
        try {
          var reads = 0;
          CachedComicImage create(Object key) => CachedComicImage(
            cacheKey: key,
            thumbnail: true,
            read: () async {
              reads++;
              return _png(40, 80);
            },
          );
          final first = create(Object());
          await _resolve(first);
          await _resolve(create(Object()));
          expect(
            cache.currentSizeBytes,
            lessThanOrEqualTo(cache.maximumSizeBytes),
          );
          await _resolve(first);
          expect(reads, 3);
        } finally {
          cache.maximumSizeBytes = oldBudget;
        }
      });
    },
  );

  testWidgets(
    'failed reads can retry and changed entry versions use a new cache key',
    (tester) async {
      await tester.runAsync(() async {
        final identity = Object();
        var reads = 0;
        var fail = true;
        CachedComicImage create(int version) => CachedComicImage(
          cacheKey: (identity, version),
          thumbnail: true,
          read: () async {
            reads++;
            if (fail) throw StateError('Read failed');
            return _png(20, 30);
          },
        );
        await expectLater(_resolve(create(1)), throwsStateError);
        fail = false;
        await _resolve(create(1));
        await _resolve(create(2));
        expect(reads, 3);
      });
    },
  );
}
