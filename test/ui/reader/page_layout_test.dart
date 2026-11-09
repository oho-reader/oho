import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/page.dart';
import 'package:oho/ui/reader/preferences.dart';
import 'package:oho/ui/reader/viewport.dart';
import 'package:oho/ui/theme.dart';

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings(mode: ReadingMode.leftToRight);
}

class _UnavailableChapter implements ChapterContent {
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async =>
      throw StateError('Unavailable');
}

void main() {
  for (final size in [const Size(320, 640), const Size(768, 400)]) {
    testWidgets('reader controls and floating action respect insets at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 32);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [readerSettingsProvider.overrideWith(_Settings.new)],
          child: MaterialApp(
            theme: buildAppTheme(ColorScheme.fromSeed(seedColor: Colors.pink)),
            home: ReaderPage(
              chapter: _UnavailableChapter(),
              hasNextChapter: true,
              onNextChapter: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final viewport = tester.getRect(find.byType(ReaderViewport));
      expect(viewport.top, 24);
      expect(viewport.bottom, size.height - 32);
      expect(
        tester.getRect(find.byType(BackButton)).top,
        greaterThanOrEqualTo(24),
      );
      expect(
        tester.getRect(find.byType(Slider)).bottom,
        lessThanOrEqualTo(size.height - 32),
      );
      await tester.tapAt(Offset(viewport.center.dx, viewport.top + 100));
      // The reader waits for the double-tap window before toggling controls.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing);
      await tester.dragFrom(viewport.center, const Offset(-100, 0));
      await tester.pumpAndSettle();
      final button = find.byTooltip('下一章');
      expect(button, findsOneWidget);
      expect(
        tester.getRect(button).bottom,
        lessThanOrEqualTo(size.height - 32 - 16),
      );
      ScaffoldMessenger.of(tester.element(button)).showSnackBar(
        const SnackBar(content: Text('Notice'), duration: Duration(minutes: 1)),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(button).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(SnackBar)).top - 16),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
