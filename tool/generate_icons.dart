import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

// Run from the project root: dart run tool/generate_icons.dart
void main() {
  final logo = img.decodePng(File('assets/images/logo.png').readAsBytesSync());
  if (logo == null) throw StateError('Cannot decode assets/images/logo.png');

  // The source includes transparent padding and its own rounded-square mask.
  // Crop to the pink tile, leaving the book and lettering untouched. Extend
  // each row's pink edge through the rounded corners; the OS owns the mask.
  final artwork = img.copyCrop(logo, x: 108, y: 115, width: 1038, height: 1038);
  for (var y = 0; y < artwork.height; y++) {
    var left = 0;
    var right = artwork.width - 1;
    while (artwork.getPixel(left, y).a < 250) {
      left++;
    }
    while (artwork.getPixel(right, y).a < 250) {
      right--;
    }
    // Sample inside the tile to avoid its anti-aliased outline.
    left += 8;
    right -= 8;
    final leftColor = artwork.getPixel(left, y);
    final rightColor = artwork.getPixel(right, y);
    for (var x = 0; x < left; x++) {
      artwork.setPixel(x, y, leftColor);
    }
    for (var x = right + 1; x < artwork.width; x++) {
      artwork.setPixel(x, y, rightColor);
    }
  }

  img.Image square(int size, {double scale = 1}) {
    final resized = img.copyResize(
      artwork,
      width: (size * scale).round(),
      height: (size * scale).round(),
      interpolation: img.Interpolation.average,
    );
    // Adaptive icons need a smaller central subject, not a smaller pink tile.
    // Extend the background to cover the full canvas at every platform size.
    final canvas = img.Image(width: size, height: size, numChannels: 3);
    final inset = (size - resized.width) ~/ 2;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        canvas.setPixel(
          x,
          y,
          resized.getPixel(
            (x - inset).clamp(0, resized.width - 1),
            (y - inset).clamp(0, resized.height - 1),
          ),
        );
      }
    }
    return canvas;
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
      square((48 * density.value).round()),
    );
    // Keep the artwork within the adaptive icon's central safe area.
    save(
      '$res/mipmap-${density.key}/ic_launcher_foreground.png',
      square((108 * density.value).round(), scale: 2 / 3),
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
    save('$iconSet/$filename', square((points * scale).round()));
  }
}
