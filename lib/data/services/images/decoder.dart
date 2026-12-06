import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_avif_platform_interface/flutter_avif_platform_interface.dart';
import 'package:koni_jxl_flutter/koni_jxl_flutter.dart';

/// Selects by content: imported pages deliberately have no image extension.
/// [cacheWidth] also reaches decoders that bypass Flutter's resize callback.
ImageProvider comicImageProvider(Uint8List bytes, {int? cacheWidth}) {
  if (_isAvif(bytes)) return _AvifMemoryImage(bytes, cacheWidth: cacheWidth);
  if (_isJxl(bytes)) {
    return JxlImageProvider.memory(bytes, cacheWidth: cacheWidth);
  }
  final provider = MemoryImage(bytes);
  return cacheWidth == null
      ? provider
      : ResizeImage.resizeIfNeeded(cacheWidth, null, provider);
}

/// Decodes the first visible frame. The caller owns and must dispose the image.
/// Used for download validation without populating the global image cache.
Future<ui.Image> decodeComicImage(Uint8List bytes, {int? targetWidth}) async {
  if (_isJxl(bytes)) {
    return decodeJxlToUiImage(bytes, cacheWidth: targetWidth);
  }
  if (_isAvif(bytes)) {
    // Await the platform operation directly so asynchronous decoder failures
    // reach callers instead of being lost in the plugin's image completer.
    final frame = await FlutterAvifPlatform.api.decodeSingleFrameImage(
      avifBytes: bytes,
    );
    if (frame.width <= 0 ||
        frame.height <= 0 ||
        frame.data.length != frame.width * frame.height * 4) {
      throw const FormatException('AVIF 图片数据损坏');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      Uint8List.fromList(frame.data),
    );
    try {
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: frame.width,
        height: frame.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      try {
        final codec = await descriptor.instantiateCodec(
          targetWidth: targetWidth != null && targetWidth < frame.width
              ? targetWidth
              : null,
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: targetWidth);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Thumbnail decoding preserves aspect ratio without upscaling. Tall pages are
/// height-bounded too, so webtoon previews cannot fill the decoded-image cache.
Future<ui.Image> decodeComicThumbnail(Uint8List bytes) async {
  const maxWidth = 384;
  const maxHeight = 2048;
  (int, int) dimensions(int width, int height) {
    final scale = math.min(1.0, math.min(maxWidth / width, maxHeight / height));
    return (
      math.max(1, (width * scale).round()),
      math.max(1, (height * scale).round()),
    );
  }

  if (!_isAvif(bytes) && !_isJxl(bytes)) {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final (width, height) = dimensions(descriptor.width, descriptor.height);
        final codec = await descriptor.instantiateCodec(
          targetWidth: width,
          targetHeight: height,
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  // These formats use plugin decoders instead of Flutter's encoded descriptor.
  final image = await decodeComicImage(bytes, targetWidth: maxWidth);
  final (width, height) = dimensions(image.width, image.height);
  if (image.width == width && image.height == height) return image;
  ui.Picture? picture;
  try {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    picture = recorder.endRecording();
    return await picture.toImage(width, height);
  } finally {
    picture?.dispose();
    image.dispose();
  }
}

bool _isJxl(Uint8List bytes) =>
    (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0x0a) ||
    (bytes.length >= 12 &&
        _matches(bytes, 0, const [
          0,
          0,
          0,
          12,
          0x4a,
          0x58,
          0x4c,
          0x20,
          0x0d,
          0x0a,
          0x87,
          0x0a,
        ]));

bool _isAvif(Uint8List bytes) {
  if (bytes.length < 16 ||
      !_matches(bytes, 4, const [0x66, 0x74, 0x79, 0x70])) {
    return false;
  }
  final boxSize = ByteData.sublistView(bytes).getUint32(0);
  final end = boxSize == 0 ? bytes.length : boxSize;
  // Scan major and compatible brands, excluding the minor-version field.
  for (
    var offset = 8;
    offset + 4 <= end && offset + 4 <= bytes.length;
    offset += 4
  ) {
    if (offset == 12) continue;
    if (_matches(bytes, offset, const [0x61, 0x76, 0x69, 0x66]) ||
        _matches(bytes, offset, const [0x61, 0x76, 0x69, 0x73])) {
      return true;
    }
  }
  return false;
}

bool _matches(Uint8List bytes, int offset, List<int> signature) {
  for (var index = 0; index < signature.length; index++) {
    if (bytes[offset + index] != signature[index]) return false;
  }
  return true;
}

class _AvifMemoryImage extends MemoryImage {
  const _AvifMemoryImage(super.bytes, {this.cacheWidth});

  final int? cacheWidth;

  @override
  ImageStreamCompleter loadImage(
    MemoryImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    decodeComicImage(
      bytes,
      targetWidth: cacheWidth,
    ).then((image) => ImageInfo(image: image)),
  );

  @override
  bool operator ==(Object other) =>
      other is _AvifMemoryImage &&
      other.bytes == bytes &&
      other.cacheWidth == cacheWidth;

  @override
  int get hashCode => Object.hash(bytes, cacheWidth);
}
