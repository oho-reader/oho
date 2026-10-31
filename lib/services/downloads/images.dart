import 'dart:typed_data';

import '../reader/images.dart';

/// Rejects HTTP error bodies and broken images before a page is checkpointed.
Future<void> validateDownloadedImage(Uint8List bytes) async {
  final image = await decodeComicImage(bytes);
  image.dispose();
}
