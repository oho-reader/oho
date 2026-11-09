import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final icons = [
    ...Directory('ios/Runner/Assets.xcassets/AppIcon.appiconset')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.png')),
    ...Directory('android/app/src/main/res')
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (file) =>
              RegExp(r'ic_launcher(_foreground)?\.png$').hasMatch(file.path),
        ),
  ];

  test(
    'launcher icons fill every edge with opaque pink, without a white frame',
    () {
      expect(icons, isNotEmpty);
      for (final file in icons) {
        final icon = img.decodePng(file.readAsBytesSync())!;
        expect(icon.width, icon.height, reason: file.path);
        for (var i = 0; i < icon.width; i++) {
          final edge = [
            icon.getPixel(i, 0),
            icon.getPixel(i, icon.height - 1),
            icon.getPixel(0, i),
            icon.getPixel(icon.width - 1, i),
          ];
          for (final pixel in edge) {
            expect(pixel.a, 255, reason: '${file.path}: transparent edge');
            expect(pixel.r, greaterThan(pixel.g + 40), reason: file.path);
            expect(pixel.r, greaterThan(pixel.b + 20), reason: file.path);
          }
        }
        if (file.path.startsWith('ios')) {
          expect(icon.numChannels, 3, reason: 'iOS icons must not have alpha');
        }
      }
    },
  );
}
