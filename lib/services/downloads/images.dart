import 'dart:typed_data';
import 'dart:ui' as ui;

/// Rejects HTTP error bodies and broken images before a page is checkpointed.
Future<void> validateDownloadedImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    frame.image.dispose();
  } finally {
    codec.dispose();
  }
}
