import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:oho/data/services/images/decoder.dart';

/// Stable keys reuse Flutter's bounded decoded-image LRU, without retaining raw
/// original bytes or keeping hidden widget/provider instances alive.
class CachedComicImage extends ImageProvider<CachedComicImage> {
  const CachedComicImage({
    required this.cacheKey,
    required this.read,
    this.thumbnail = false,
  });

  final Object cacheKey;
  final Future<Uint8List> Function() read;
  final bool thumbnail;

  @override
  Future<CachedComicImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CachedComicImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load());

  Future<ImageInfo> _load() async {
    try {
      final bytes = await read();
      final image = thumbnail
          ? await decodeComicThumbnail(bytes)
          : await decodeComicImage(bytes);
      return ImageInfo(image: image);
    } catch (_) {
      // A failed load must not poison the stable key on the next attempt.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CachedComicImage &&
      other.cacheKey == cacheKey &&
      other.thumbnail == thumbnail;

  @override
  int get hashCode => Object.hash(cacheKey, thumbnail);
}
