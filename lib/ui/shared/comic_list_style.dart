import 'package:material_ui/material_ui.dart';

/// Fixed list typography. System text scaling is still applied by Flutter.
abstract final class ComicListStyle {
  static const title = TextStyle(
    fontSize: 14,
    height: 1.2,
    fontWeight: FontWeight.w500,
  );
  static const subtitle = TextStyle(fontSize: 12, height: 1.2);
  static const metadata = TextStyle(fontSize: 11, height: 1.2);
  static const tag = TextStyle(fontSize: 11, height: 1.15);
  static const tagHorizontalPadding = 6.0;
  static const tagVerticalPadding = 2.0;
  static const gap = 3.0;
}
