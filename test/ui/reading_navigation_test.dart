import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/comics/chapter_directory.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/reader/page.dart';
import 'package:oho/ui/reader/preferences.dart';
import 'package:oho/ui/reader/viewport.dart';
import 'package:oho/ui/theme.dart';

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings(mode: ReadingMode.leftToRight);
}

class _Chapter implements ChapterContent {
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async => throw StateError('No image');
}

Future<void> _mount(
  WidgetTester tester,
  Future<ChapterContent> Function(String) load, {
  String? chapterId,
  int? pageIndex,
  bool adjacent = false,
}) async {
  final directory = ChapterDirectory(
    (_) async => {
      'items': [
        {'id': 'one', 'title': 'Chapter', 'order': 1},
        if (adjacent) {'id': 'two', 'title': 'Second chapter', 'order': 2},
      ],
    },
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [readerSettingsProvider.overrideWith(_Settings.new)],
      child: MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => const ReadingNavigation().open(
                context,
                comic: const ComicIdentity('test', 'comic'),
                chapterDirectory: directory,
                adjacentChapter: adjacent ? directory.adjacent : null,
                loadChapter: load,
                explicitChapterId: chapterId,
                explicitPageIndex: pageIndex,
              ),
              child: const Text('Read'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Read'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets(
    'boundary gap shows the adjacent directory title and switches once',
    (tester) async {
      final loaded = <String>[];
      await _mount(tester, (id) async {
        loaded.add(id);
        return _Chapter();
      }, adjacent: true);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ReaderViewport)),
      );
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();
      expect(find.text('Second chapter'), findsOneWidget);
      expect(find.text('松开进入下一章'), findsOneWidget);
      expect(loaded, ['one']);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(loaded, ['one', 'two']);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  for (final entry in ['resume', 'chapter', 'thumbnail']) {
    testWidgets(
      '$entry opens the reading route before chapter loading finishes',
      (tester) async {
        final loading = Completer<ChapterContent>();
        await _mount(
          tester,
          (_) => loading.future,
          chapterId: entry == 'resume' ? null : 'one',
          pageIndex: entry == 'thumbnail' ? 0 : null,
        );
        expect(find.text('Read').hitTestable(), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        loading.complete(_Chapter());
        await tester.pumpAndSettle();
        expect(find.byType(ReaderPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Read').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('initial failure stays on the reading route and can be retried', (
    tester,
  ) async {
    final first = Completer<ChapterContent>();
    final retry = Completer<ChapterContent>();
    var attempts = 0;
    await _mount(tester, (_) => attempts++ == 0 ? first.future : retry.future);
    first.completeError(StateError('Chapter unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Read').hitTestable(), findsNothing);
    expect(find.byType(PageError), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    retry.complete(_Chapter());
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'return during loading ignores late ${fails ? 'failure' : 'success'}',
      (tester) async {
        final loading = Completer<ChapterContent>();
        await _mount(tester, (_) => loading.future);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Read').hitTestable(), findsOneWidget);
        if (fails) {
          loading.completeError(StateError('Late failure'));
        } else {
          loading.complete(_Chapter());
        }
        await tester.pumpAndSettle();
        expect(find.text('Read').hitTestable(), findsOneWidget);
        expect(find.byType(ReaderPage), findsNothing);
        expect(find.byType(PageError), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
