import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/ui/shared/comic_cover.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _Comics extends ComicsService {
  _Comics(this.bytes);
  final Future<Uint8List?> bytes;
  @override
  Future<Uint8List?> thumbnail(ComicSummary summary) => bytes;
}

class _Chapter implements ReadingChapter {
  _Chapter(this.bytes);
  final Future<Uint8List> bytes;
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) => bytes;
}

Widget _app(Widget cover) => MaterialApp(
  home: Scaffold(body: Center(child: cover)),
);

void main() {
  for (final outcome in ['success', 'failure', 'missing', 'invalid image']) {
    testWidgets('Thumbnail reserves blank space until $outcome', (
      tester,
    ) async {
      final bytes = Completer<Uint8List?>();
      await tester.pumpWidget(
        _app(
          ComicThumbnail(
            content: _Comics(bytes.future),
            summary: const ComicSummary(
              sourceId: 'fake',
              id: 'one',
              title: 'Comic',
            ),
          ),
        ),
      );
      final cover = find.byType(ComicCover);
      expect(tester.getSize(cover), const Size(96, 128));
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      switch (outcome) {
        case 'success':
          bytes.complete(_png);
        case 'failure':
          bytes.completeError(StateError('Offline'));
        case 'missing':
          bytes.complete(null);
        case 'invalid image':
          bytes.complete(Uint8List.fromList([1, 2, 3]));
      }
      await tester.pumpAndSettle();
      if (outcome == 'success') {
        // Decode is asynchronous even after the byte request completes.
        await tester.runAsync(
          () => precacheImage(MemoryImage(_png), tester.element(cover)),
        );
        await tester.pumpAndSettle();
        expect(find.byType(Image), findsOneWidget);
        expect(find.byType(Icon), findsNothing);
      } else if (outcome == 'invalid image') {
        for (var i = 0; i < 10 && find.byType(Icon).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      } else {
        expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      }
      expect(tester.getSize(cover), const Size(96, 128));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Chapter cover stays blank during IO and shows failure placeholder',
    (tester) async {
      final bytes = Completer<Uint8List>();
      await tester.pumpWidget(
        _app(ChapterCover(chapter: _Chapter(bytes.future))),
      );
      expect(tester.getSize(find.byType(ComicCover)), const Size(96, 128));
      expect(find.byType(Icon), findsNothing);
      bytes.completeError(StateError('File unavailable'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Absent chapter immediately shows unavailable placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const ChapterCover()));
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  testWidgets('Cached bytes are not replaced with a loading placeholder', (
    tester,
  ) async {
    final snapshot = AsyncSnapshot<Uint8List?>.withData(
      ConnectionState.waiting,
      _png,
    );
    await tester.pumpWidget(_app(ComicCover.snapshot(snapshot)));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
    expect(tester.widget<ComicCover>(find.byType(ComicCover)).loading, isFalse);
  });
}
