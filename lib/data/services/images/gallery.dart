import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:gal/gal.dart';
import 'package:oho/data/services/images/decoder.dart';

/// Saves decoded images as PNG so source formats such as JXL and AVIF also
/// work on devices whose photo library cannot import those formats directly.
Future<void> saveImageToGallery(Uint8List bytes) async {
  if (!await Gal.hasAccess() && !await Gal.requestAccess()) {
    throw const GallerySaveException('没有相册保存权限，请在系统设置中允许添加照片');
  }
  final image = await decodeComicImage(bytes);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw const GallerySaveException('无法转换图片');
    await Gal.putImageBytes(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      name: 'oho_cover_${DateTime.now().microsecondsSinceEpoch}',
    );
  } on GalException catch (error) {
    throw GallerySaveException(switch (error.type) {
      GalExceptionType.accessDenied => '没有相册保存权限，请在系统设置中允许添加照片',
      GalExceptionType.notEnoughSpace => '存储空间不足',
      GalExceptionType.notSupportedFormat => '系统相册不支持此图片格式',
      GalExceptionType.unexpected => '系统相册保存失败',
    });
  } finally {
    image.dispose();
  }
}

class GallerySaveException implements Exception {
  const GallerySaveException(this.message);
  final String message;

  @override
  String toString() => message;
}
