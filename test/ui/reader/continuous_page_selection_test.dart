import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/chapter_image_cache.dart';
import 'package:oho/ui/reader/reader_viewport.dart';

class _Chapter implements ChapterContent {
  @override
  int get pageCount => 3;
  @override
  String get title => 'Chapter';
  @override
  Future<Uint8List> readPage(int index) async => Uint8List.fromList([index]);
}

void main() {
  testWidgets(
    'short edge images remain selectable when center is in their neighbor',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final images = <ui.Image>[];
      for (final height in [80, 1000, 80]) {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawColor(Colors.black, ui.BlendMode.src);
        final picture = recorder.endRecording();
        images.add(picture.toImageSync(400, height));
        picture.dispose();
      }
      addTearDown(() {
        for (final image in images) {
          image.dispose();
        }
      });
      final cache = ChapterImageCache(
        _Chapter(),
        decode: (bytes) async => images[bytes.first].clone(),
      );
      addTearDown(cache.dispose);
      await tester.runAsync(cache.prepare);
      var selected = 0;
      var visible = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ReaderViewport(
            cache: cache,
            mode: ReadingMode.continuous,
            pageIndex: 0,
            onPageChanged: (value) => selected = value,
            onVisiblePagesChanged: (values) => visible = values,
            onToggleControls: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(visible, containsAll([0, 1]));
      expect(selected, 0);
      await tester.drag(find.byType(ReaderViewport), const Offset(0, -1600));
      await tester.pumpAndSettle();
      expect(visible, containsAll([1, 2]));
      expect(selected, 2);
      await tester.drag(find.byType(ReaderViewport), const Offset(0, 1600));
      await tester.pumpAndSettle();
      expect(selected, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
