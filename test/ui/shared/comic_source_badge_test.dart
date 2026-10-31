import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';

void main() {
  for (final name in ['LANraragi', 'LANraragi Server']) {
    testWidgets('$name is not truncated when space is available', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: ComicSourceBadge(name: name)),
          ),
        ),
      );
      final label = tester.renderObject<RenderParagraph>(find.text(name));
      expect(label.didExceedMaxLines, isFalse);
    });
  }
}
