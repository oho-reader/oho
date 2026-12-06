import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/reader/reading_navigation.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';
import 'package:oho/ui/reader/reader_viewport.dart';
import 'package:oho/ui/app_theme.dart';

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings(mode: ReadingMode.leftToRight);
}

class _Chapter implements ChapterContent {
  _Chapter({this.pageCount = 1});
  @override
  String get title => 'Chapter';
  @override
  final int pageCount;
  @override
  Future<Uint8List> readPage(int index) async => throw StateError('No image');
}

Future<void> _mount(
  WidgetTester tester,
  Future<ChapterContent> Function(String) load, {
  String? chapterId,
  int? pageIndex,
  bool adjacent = false,
  HistoryRepository? history,
  void Function(Future<void> opening)? onOpen,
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
              onPressed: () {
                final opening = ReadingNavigation(history: history).open(
                  context,
                  comic: const ComicIdentity('test', 'comic'),
                  chapterDirectory: directory,
                  adjacentChapter: adjacent ? directory.adjacent : null,
                  loadChapter: load,
                  explicitChapterId: chapterId,
                  explicitPageIndex: pageIndex,
                );
                onOpen?.call(opening);
              },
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
    'suspension and route exit persist the latest displayed positions',
    (tester) async {
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final history = HistoryRepository(HistoryStore(database));
      late Future<void> opening;
      var finished = false;
      await _mount(
        tester,
        (_) async => _Chapter(pageCount: 10),
        chapterId: 'one',
        history: history,
        onOpen: (future) {
          opening = future;
          unawaited(future.then((_) => finished = true));
        },
      );
      await tester.pumpAndSettle();
      final viewport = tester.widget<ReaderViewport>(
        find.byType(ReaderViewport),
      );
      viewport.onPositionChanged!(
        const ReadingPosition(pageIndex: 5, pageOffset: 0.4),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      final suspended = await tester.runAsync(
        () => history.find(const ComicIdentity('test', 'comic')),
      );
      expect(suspended!.position.pageIndex, 5);
      expect(suspended.position.pageOffset, 0.4);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      viewport.onPositionChanged!(
        const ReadingPosition(pageIndex: 9, completed: true),
      );
      await tester.pageBack();
      expect(finished, isFalse);
      await tester.pumpAndSettle();
      await tester.runAsync(() => opening);
      expect(finished, isTrue);
      final exited = await tester.runAsync(
        () => history.find(const ComicIdentity('test', 'comic')),
      );
      expect(exited!.position.pageIndex, 9);
      expect(exited.position.completed, isTrue);
      expect(find.text('Read').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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

  testWidgets(
    'failed switching reports feedback and leaves the chapter usable',
    (tester) async {
      var fail = true;
      final loaded = <String>[];
      await _mount(tester, (id) async {
        loaded.add(id);
        if (id == 'two' && fail) throw StateError('Unavailable chapter');
        return _Chapter();
      }, adjacent: true);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('下一章'));
      await tester.pumpAndSettle();
      expect(find.textContaining('切换章节失败'), findsOneWidget);
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(find.text('Chapter'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      fail = false;
      await tester.tap(find.byTooltip('下一章'));
      await tester.pumpAndSettle();
      expect(loaded, ['one', 'two', 'two']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  for (final fails in [false, true]) {
    testWidgets(
      'exit during switching ignores late ${fails ? 'failure' : 'success'}',
      (tester) async {
        final loading = Completer<ChapterContent>();
        late Future<void> opening;
        await _mount(
          tester,
          (id) async => id == 'one' ? _Chapter() : loading.future,
          adjacent: true,
          onOpen: (future) => opening = future,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('下一章'));
        await tester.pump();
        await tester.pageBack();
        await tester.pumpAndSettle();
        await opening;
        expect(find.text('Read').hitTestable(), findsOneWidget);
        if (fails) {
          loading.completeError(StateError('Late switch failure'));
        } else {
          loading.complete(_Chapter());
        }
        await tester.pumpAndSettle();
        expect(find.byType(ReaderPage), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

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

  testWidgets('exiting after moving to an unloaded page still saves progress', (
    tester,
  ) async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final history = HistoryRepository(HistoryStore(database));
    late Future<void> opening;
    await _mount(
      tester,
      (_) async => _Chapter(pageCount: 10),
      chapterId: 'one',
      history: history,
      onOpen: (future) => opening = future,
    );
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(6);
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.runAsync(() => opening);

    final saved = await tester.runAsync(
      () => history.find(const ComicIdentity('test', 'comic')),
    );
    expect(saved!.position.pageIndex, 6);
    expect(tester.takeException(), isNull);
  });
}
