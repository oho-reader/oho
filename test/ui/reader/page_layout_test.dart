import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';
import 'package:oho/ui/reader/reader_viewport.dart';
import 'package:oho/ui/app_theme.dart';

class _Settings extends ReaderPreferencesNotifier {
  _Settings([this.mode = ReadingMode.leftToRight]);
  final ReadingMode mode;

  @override
  ReaderSettings build() => ReaderSettings(mode: mode);
}

class _UnavailableChapter implements ChapterContent {
  _UnavailableChapter({this.pageCount = 1});

  @override
  String get title => 'Chapter';
  @override
  final int pageCount;
  @override
  Future<Uint8List> readPage(int index) async =>
      throw StateError('Unavailable');
}

void main() {
  for (final mode in ReadingMode.values) {
    testWidgets('$mode exposes chapter hints on the real reading surface', (
      tester,
    ) async {
      var switched = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            readerSettingsProvider.overrideWith(() => _Settings(mode)),
          ],
          child: MaterialApp(
            scrollBehavior: const AppScrollBehavior(),
            home: ReaderPage(
              chapter: _UnavailableChapter(),
              hasPreviousChapter: false,
              hasNextChapter: true,
              nextChapterTitle: 'Next title',
              onPreviousChapter: () {},
              onNextChapter: () => switched++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final center = tester.getCenter(find.byType(ReaderViewport));
      if (mode == ReadingMode.continuous) {
        final previous = await tester.startGesture(center);
        await previous.moveBy(const Offset(0, 30));
        await tester.pump();
        await previous.moveBy(const Offset(0, 30));
        await tester.pump();
        final hint = tester.getRect(find.text('已是第一章'));
        final toolbar = tester.getRect(
          find
              .ancestor(
                of: find.byType(BackButton),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(hint.overlaps(toolbar), isFalse);
        await previous.up();
        await tester.pumpAndSettle();
      }
      final step = mode == ReadingMode.continuous
          ? const Offset(0, -40)
          : Offset(mode == ReadingMode.rightToLeft ? 40 : -40, 0);
      final gesture = await tester.startGesture(center);
      await gesture.moveBy(step);
      await tester.pump();
      await gesture.moveBy(step * 2);
      await tester.pump();
      expect(find.text('松开进入下一章'), findsOneWidget);
      expect(find.text('Next title'), findsOneWidget);
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
      expect(switched, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(switched, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('ordinary swipe onto the last page does not switch chapters', (
    tester,
  ) async {
    var switched = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [readerSettingsProvider.overrideWith(_Settings.new)],
        child: MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: ReaderPage(
            chapter: _UnavailableChapter(pageCount: 2),
            hasNextChapter: true,
            onNextChapter: () => switched++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.dragFrom(
      tester.getCenter(find.byType(ReaderViewport)),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    expect(switched, 0);
    expect(find.text('松开进入下一章'), findsNothing);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ReaderViewport)),
    );
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(find.text('松开进入下一章'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(switched, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
