import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/downloads.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/downloads/downloads.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/ui/downloads/chapter_download_page.dart';
import 'package:oho/ui/downloads/downloads_page.dart';
import 'package:oho/ui/shared/comic_cover.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';
import 'package:oho/ui/local/local_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/ui/downloads/download_settings_page.dart';

import '../support/reader_settings.dart';

class _Chapter implements ReadingChapter {
  _Chapter(this.title, this.bytes);
  @override
  final String title;
  final Uint8List bytes;
  @override
  int get pageCount => 2;
  @override
  Future<Uint8List> readPage(int index) async => bytes;
}

const comic = ComicSummary(
  sourceId: 'source',
  id: 'comic',
  title: 'Downloaded comic',
  tags: [
    ComicTag(kind: 'author', name: 'Artist'),
    ComicTag(kind: 'genre', name: 'Adventure'),
  ],
);
const chapters = [
  ComicChapter(id: 'one', title: 'Chapter One', order: 1),
  ComicChapter(id: 'two', title: 'Chapter Two', order: 2),
];

void main() {
  late Directory folder;
  late AppDatabase db;
  late DownloadService downloads;
  late ReaderSettingsModel settings;
  late History history;
  late Uint8List bytes;
  bool closed = false;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 2);
    bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
  });
  setUp(() async {
    closed = false;
    settings = await createReaderSettings();
    folder = await Directory.systemTemp.createTemp('oho_download_ui_');
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    await db.open();
    history = History(HistoryRepository(db));
    downloads = DownloadService(
      DownloadsModel(DownloadsRepository(db)),
      folder,
      loadChapter: (_, id) async =>
          _Chapter(chapters.firstWhere((c) => c.id == id).title, bytes),
    );
    await downloads.initialize(monitorNetwork: false);
  });
  tearDown(() async {
    if (!closed) await downloads.close();
    await db.close();
    await folder.delete(recursive: true);
  });
  Widget app(Widget home) => ProviderScope(
    overrides: [
      downloadsProvider.overrideWithValue(downloads),
      historyProvider.overrideWithValue(history),
      readerSettingsModelProvider.overrideWithValue(settings),
    ],
    child: MaterialApp(home: home),
  );
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 3),
    );
  }

  Future<void> complete(WidgetTester tester) async {
    await tester.runAsync(() async {
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.enqueue(comic, chapters);
      await downloads.idle;
    });
  }

  testWidgets(
    'download page paginates, selects chapters and prevents duplicates',
    (tester) async {
      final directory = ComicDirectoryService(
        (cursor) async => {
          'items': [
            if (cursor == null)
              {'id': 'one', 'title': 'Chapter One', 'order': 1}
            else
              {'id': 'two', 'title': 'Chapter Two', 'order': 2},
          ],
          'nextCursor': cursor == null ? 'next' : null,
        },
      );
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openChapterDownloadPage(
                  context,
                  comic: comic,
                  directory: directory,
                  downloads: downloads,
                ),
                child: const Text('download'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('download'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ChapterDownloadPage), findsOneWidget);
      expect(find.byType(TextButton).hitTestable(), findsNothing);
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every(
              (tile) =>
                  tile.value == false &&
                  tile.controlAffinity == ListTileControlAffinity.trailing,
            ),
        isTrue,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) => widget is IconButton && widget.tooltip == '全选',
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '下载'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byTooltip('加载更多章节'));
      await settle(tester);
      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((c) => c.value == true),
        isTrue,
      );
      await tester.tap(find.byTooltip('全不选'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((tile) => tile.value == false),
        isTrue,
      );
      await tester.tap(find.text('Chapter One'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('反选'));
      await tester.pumpAndSettle();
      final tiles = tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .toList();
      expect(tiles.first.value, isFalse);
      expect(tiles.last.value, isTrue);
      await tester.tap(find.byTooltip('全不选'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '下载'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '下载'));
      await settle(tester);
      expect(downloads.tasks, hasLength(2));
      expect(
        (await tester.runAsync(() => DownloadsRepository(db).tasks()))!,
        hasLength(2),
      );
      await tester.tap(find.text('download'));
      await settle(tester);
      expect(find.text('已在下载队列'), findsNWidgets(2));
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((c) => c.onChanged == null),
        isTrue,
      );
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(find.byType(ChapterDownloadPage), findsNothing);
      expect(downloads.tasks, hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await downloads.close();
      closed = true;
    },
  );

  testWidgets(
    'local opens fallback immediately, records progress and switches chapters offline',
    (tester) async {
      await complete(tester);
      await tester.runAsync(
        () => history.save(
          comic: comic.identity,
          chapterId: 'not-downloaded',
          title: 'Online',
          pageCount: 5,
          position: const ReadingPosition(pageIndex: 3),
        ),
      );
      downloads.updateNetwork(connected: false, wifi: false);
      await tester.pumpWidget(app(const LocalComicsPage()));
      await settle(tester);
      expect(find.text('2 章已下载'), findsOneWidget);
      await tester.tap(find.text(comic.title));
      await settle(tester);
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(
        tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
        'Chapter One',
      );
      expect(
        (await tester.runAsync(() => history.find(comic.identity)))!.chapterId,
        'one',
      );
      await tester.tap(find.byTooltip('章节'));
      await settle(tester);
      expect(find.text('Chapter Two'), findsOneWidget);
      await tester.tap(find.text('Chapter Two'));
      await settle(tester);
      expect(
        tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
        'Chapter Two',
      );
      expect(
        (await tester.runAsync(() => history.find(comic.identity)))!.chapterId,
        'two',
      );
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.text(comic.title));
      await settle(tester);
      expect(
        tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
        'Chapter Two',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await downloads.close();
      closed = true;
    },
  );

  testWidgets(
    'local selection expands first, toggles whole comic and deletes individual chapters',
    (tester) async {
      await complete(tester);
      await tester.pumpWidget(app(const LocalComicsPage()));
      await settle(tester);
      expect(find.byTooltip('选择'), findsNothing);
      await tester.longPress(find.text(comic.title));
      await tester.pumpAndSettle();
      expect(find.text('已选 0'), findsOneWidget);
      expect(find.text('Chapter One'), findsOneWidget);
      await tester.tap(find.text(comic.title));
      await tester.pumpAndSettle();
      expect(find.text('已选 2'), findsOneWidget);
      await tester.tap(find.text(comic.title));
      await tester.pumpAndSettle();
      expect(find.text('已选 0'), findsOneWidget);
      await tester.tap(find.text('Chapter One'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '删除'));
      await settle(tester);
      expect(downloads.chapters.single.chapter.id, 'two');
      expect(find.text('1 章已下载'), findsOneWidget);
      expect(find.byTooltip('选择'), findsNothing);
      await tester.longPress(find.text(comic.title));
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '删除'));
      await settle(tester);
      expect(find.text('暂无本地漫画'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await downloads.close();
      closed = true;
    },
  );

  testWidgets(
    'queue controls pause, resume and cancel without publishing incomplete content',
    (tester) async {
      await tester.runAsync(() => downloads.enqueue(comic, [chapters.first]));
      await tester.pumpWidget(app(const DownloadsPage()));
      await settle(tester);
      expect(find.text(comic.title), findsOneWidget);
      expect(find.byType(ComicCover), findsOneWidget);
      expect(tester.getSize(find.byType(ComicCover)), const Size(96, 128));
      expect(find.text('Chapter One'), findsNothing);
      expect(find.textContaining('1 章待完成'), findsOneWidget);
      await tester.tap(find.text(comic.title));
      await settle(tester);
      expect(find.text('Chapter One'), findsOneWidget);
      expect(find.textContaining('等待网络 · 0 / ?'), findsOneWidget);
      await tester.tap(find.byTooltip('全部暂停'));
      await settle(tester);
      expect(find.textContaining('已暂停 · 0 / ?'), findsOneWidget);
      await tester.tap(find.byTooltip('全部继续'));
      await settle(tester);
      expect(find.textContaining('等待网络 · 0 / ?'), findsOneWidget);
      await tester.tap(find.byTooltip('取消任务'));
      await settle(tester);
      expect(downloads.tasks, isEmpty);
      expect(find.textContaining('暂无下载任务'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await downloads.close();
      closed = true;
    },
  );

  testWidgets(
    'completed downloads leave the queue but remain available locally',
    (tester) async {
      await complete(tester);
      // Re-read persisted metadata to exercise offline display after restart.
      await tester.runAsync(() => downloads.model.restore());
      downloads.updateNetwork(connected: false, wifi: false);
      await tester.pumpWidget(app(const DownloadsPage()));
      await settle(tester);
      expect(find.text('暂无下载任务'), findsOneWidget);
      expect(find.text(comic.title), findsNothing);
      expect(downloads.tasks, isEmpty);
      expect(downloads.chapters, hasLength(2));
      await tester.pumpWidget(app(const LocalComicsPage()));
      await settle(tester);
      expect(find.text(comic.title), findsOneWidget);
      expect(find.text('2 章已下载'), findsOneWidget);
      expect(
        tester.getBottomRight(find.byType(ComicSourceBadge)).dx,
        tester.view.physicalSize.width / tester.view.devicePixelRatio - 24,
      );
      expect(
        tester.getTopLeft(find.text('2 章已下载')).dx,
        tester.getTopLeft(find.text(comic.title)).dx,
      );
      expect(find.text('source'), findsOneWidget);
      expect(find.widgetWithText(ComicSourceBadge, 'source'), findsOneWidget);
      expect(find.text('Artist'), findsOneWidget);
      expect(find.text('Adventure'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('chapter controls are scoped and update through completion', (
    tester,
  ) async {
    const other = ComicSummary(
      sourceId: 'source',
      id: 'other',
      title: 'Other comic',
    );
    await tester.runAsync(() async {
      await downloads.enqueue(comic, chapters);
      await downloads.enqueue(other, [chapters.first]);
    });
    downloads.model.updateTask(
      downloads.tasks.first,
      state: DownloadState.failed,
      error: 'limitExceeded: Response body too large',
    );
    downloads.model.changed();
    await tester.pumpWidget(app(const DownloadsPage()));
    await settle(tester);
    expect(find.textContaining('1 失败'), findsOneWidget);
    await tester.tap(find.text(comic.title));
    await settle(tester);
    expect(
      find.textContaining('limitExceeded: Response body too large'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('继续或重试'));
    await settle(tester);
    expect(find.textContaining('limitExceeded'), findsNothing);
    await tester.tap(find.byTooltip('全部暂停'));
    await settle(tester);
    expect(
      downloads.tasks.take(2).every((t) => t.state == DownloadState.paused),
      isTrue,
    );
    expect(downloads.tasks.last.state, DownloadState.queued);
    await tester.tap(find.byTooltip('全部继续'));
    await settle(tester);
    await tester.runAsync(() async {
      await downloads.pause(downloads.tasks[1].id);
      await downloads.pause(downloads.tasks.last.id);
      downloads.updateNetwork(connected: true, wifi: true);
      await downloads.idle;
    });
    await settle(tester);
    expect(find.text('Chapter One'), findsNothing);
    expect(find.text('Chapter Two'), findsOneWidget);
    expect(downloads.chapters, hasLength(1));
    await tester.tap(find.byTooltip('继续或重试'));
    await settle(tester);
    await tester.runAsync(() => downloads.idle);
    await settle(tester);
    expect(find.text('暂无下载任务'), findsOneWidget);
    expect(find.byTooltip('取消任务'), findsNothing);
    expect(downloads.forComic(comic.identity), hasLength(2));
    await tester.pageBack();
    await settle(tester);
    expect(find.text(comic.title), findsNothing);
    expect(find.text(other.title), findsOneWidget);
    expect(downloads.tasks.single.state, DownloadState.paused);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets('settings navigate to download policy and preserve changes', (
    tester,
  ) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: settings, downloads: downloads),
    );
    await tester.tap(find.byTooltip('设置'));
    await settle(tester);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('仅 Wi-Fi 下载'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '下载'));
    await settle(tester);
    expect(find.byType(DownloadSettingsPage), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    await tester.tap(find.text('仅 Wi-Fi 下载'));
    await settle(tester);
    expect(downloads.wifiOnly, isFalse);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.pageBack();
    await settle(tester);
    expect(find.byType(SwitchListTile), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '下载'));
    await settle(tester);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await downloads.close();
    closed = true;
  });
}
