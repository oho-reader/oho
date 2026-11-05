import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

// Run from the project root: dart run tool/generate_icons.dart
void main() {
  final logo = img.decodePng(File('assets/images/logo.png').readAsBytesSync());
  if (logo == null) throw StateError('Cannot decode assets/images/logo.png');

  img.Image square(int size, {required bool opaque, double scale = 1}) {
    final canvas = img.Image(width: size, height: size, numChannels: 4);
    img.fill(canvas, color: img.ColorRgba8(255, 255, 255, opaque ? 255 : 0));
    final ratio = size * scale / math.max(logo.width, logo.height);
    final resized = img.copyResize(
      logo,
      width: (logo.width * ratio).round(),
      height: (logo.height * ratio).round(),
      interpolation: img.Interpolation.average,
    );
    img.compositeImage(
      canvas,
      resized,
      dstX: (size - resized.width) ~/ 2,
      dstY: (size - resized.height) ~/ 2,
    );
    return opaque ? canvas.convert(numChannels: 3) : canvas;
  }

  void save(String path, img.Image image) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(img.encodePng(image));
  }

  const res = 'android/app/src/main/res';
  const densities = {
    'mdpi': 1.0,
    'hdpi': 1.5,
    'xhdpi': 2.0,
    'xxhdpi': 3.0,
    'xxxhdpi': 4.0,
  };
  for (final density in densities.entries) {
    save(
      '$res/mipmap-${density.key}/ic_launcher.png',
      square((48 * density.value).round(), opaque: false),
    );
    // Keep the artwork within the adaptive icon's central safe area.
    save(
      '$res/mipmap-${density.key}/ic_launcher_foreground.png',
      square((108 * density.value).round(), opaque: false, scale: 2 / 3),
    );
  }

  const iconSet = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  final catalog = jsonDecode(
    File('$iconSet/Contents.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final generated = <String>{};
  for (final entry in catalog['images'] as List<dynamic>) {
    final icon = entry as Map<String, dynamic>;
    final filename = icon['filename'] as String;
    if (!generated.add(filename)) continue;
    final points = double.parse((icon['size'] as String).split('x').first);
    final scale = double.parse((icon['scale'] as String).replaceAll('x', ''));
    // iOS app icons must not contain an alpha channel.
    save('$iconSet/$filename', square((points * scale).round(), opaque: true));
  }
}
