import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/images/gallery.dart';
import 'package:path/path.dart' as p;

/// One destination per batch, so desktop users choose a folder only once.
abstract class ImageSaveDestination {
  static Future<ImageSaveDestination?> pick() async {
    if (Platform.isAndroid || Platform.isIOS) return _GalleryDestination();
    final directory = await FilePicker.getDirectoryPath(dialogTitle: '保存图片');
    return directory == null ? null : _DirectoryDestination(directory);
  }

  Future<void> save(Uint8List bytes);
}

class _GalleryDestination implements ImageSaveDestination {
  @override
  Future<void> save(Uint8List bytes) => saveImageToGallery(bytes);
}

class _DirectoryDestination implements ImageSaveDestination {
  _DirectoryDestination(this.directory);
  final String directory;
  int _sequence = 0;

  @override
  Future<void> save(Uint8List bytes) async {
    final image = await decodeComicImage(bytes);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('无法转换图片');
      final stem = 'oho-image-${DateTime.now().microsecondsSinceEpoch}';
      // Exclusive creation protects existing files, including concurrent saves.
      late File file;
      while (true) {
        file = File(p.join(directory, '$stem-${_sequence++}.png'));
        try {
          await file.create(exclusive: true);
          break;
        } on PathExistsException {
          continue;
        }
      }
      try {
        await file.writeAsBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          flush: true,
        );
      } catch (_) {
        await file.delete();
        rethrow;
      }
    } finally {
      image.dispose();
    }
  }
}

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
