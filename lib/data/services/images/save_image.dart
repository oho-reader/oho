import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/images/gallery.dart';

/// Mobile saves to Photos; desktop uses the system file destination picker.
Future<bool> saveReaderImage(Uint8List bytes) async {
  if (Platform.isAndroid || Platform.isIOS) {
    await saveImageToGallery(bytes);
    return true;
  }
  final image = await decodeComicImage(bytes);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('无法转换图片');
    final result = await FilePicker.saveFile(
      fileName: 'oho-image-${DateTime.now().microsecondsSinceEpoch}.png',
      bytes: png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      mimeType: 'image/png',
      dialogTitle: '保存图片',
    );
    return result != null;
  } finally {
    image.dispose();
  }
}
