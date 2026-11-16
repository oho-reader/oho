import 'dart:io';

import 'package:image/image.dart' as img;

// Run from the project root: dart run tool/generate_splash.dart
void main() {
  final logo = img.decodePng(File('assets/images/logo.png').readAsBytesSync());
  if (logo == null) throw StateError('Cannot decode assets/images/logo.png');

  void save(String path, int size, {int? canvasSize}) {
    final resized = img.copyResize(
      logo,
      width: size,
      height: size,
      interpolation: img.Interpolation.average,
    );
    final canvas = img.Image(
      width: canvasSize ?? size,
      height: canvasSize ?? size,
      numChannels: 4,
    );
    img.compositeImage(
      canvas,
      resized,
      dstX: (canvas.width - size) ~/ 2,
      dstY: (canvas.height - size) ~/ 2,
    );
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(img.encodePng(canvas));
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
    final size = (144 * density.value).round();
    save('$res/drawable-${density.key}/launch_logo.png', size);
    // Android 12 uses a 288dp icon canvas. Padding keeps the logo at 144dp
    // and inside the system splash icon's circular safe area.
    save(
      '$res/drawable-${density.key}/launch_logo_android12.png',
      size,
      canvasSize: size * 2,
    );
  }

  const images = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
  save('$images/LaunchImage.png', 144);
  save('$images/LaunchImage@2x.png', 288);
  save('$images/LaunchImage@3x.png', 432);
}
