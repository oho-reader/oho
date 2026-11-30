import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/local/local_chapters_page.dart';
import 'package:oho/ui/local/local_page.dart';

const _comic = ComicSummary(
  sourceId: 'site',
  id: 'book',
  title: 'Downloaded book',
);

class _Downloads extends ChangeNotifier implements DownloadRepository {
  final changes = StreamController<List<ChapterDownloadInfo>>.broadcast();
  bool failDelete = false;
  Set<String>? deleted;
  @override
  List<DownloadTask> get tasks => const [];
  @override
  final chapters = [
    for (var i = 1; i <= 3; i++)
      ChapterDownloadInfo(
        'download-$i',
        _comic,
        ChapterInfo(id: '$i', title: 'Chapter $i', order: i),
        1,
      ),
  ];
  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) =>
      chapters.where((c) => c.comic.identity.key == comic.key).toList();
  @override
  bool ownsCover(ComicIdentity comic) => forComic(comic).isNotEmpty;
  @override
  int coverVersion(ComicIdentity comic) => 0;
  @override
  Future<Uint8List?> coverFor(ComicIdentity comic) async => null;
  @override
  Future<Uint8List?> cover(ChapterDownloadInfo content) async => null;
  @override
  Future<void> deleteChapters(Set<String> ids) async {
    if (failDelete) throw StateError('Deletion rejected');
    deleted = ids;
    chapters.removeWhere((c) => ids.contains(c.id));
    changes.add(List.of(chapters));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Downloads downloads;
  setUp(() => downloads = _Downloads());
  tearDown(() => downloads.changes.close());

  Future<void> mount(WidgetTester tester, {bool imported = false}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadRepositoryProvider.overrideWithValue(downloads),
          localComicsProvider.overrideWith(
            (ref) => Stream.value([
              if (imported)
                ImportedComic(
                  id: 'imported',
                  title: 'Imported book',
                  pageCount: 1,
                  importedAt: DateTime(2026),
                  chapters: const [
                    ImportedChapterInfo(
                      id: 'main',
                      title: 'Main',
                      pageCount: 1,
                    ),
                  ],
                ),
            ]),
          ),
          downloadedChaptersProvider.overrideWith((ref) async* {
            yield List.of(downloads.chapters);
            yield* downloads.changes.stream;
          }),
          sourceNamesProvider.overrideWithValue({'site': 'Site'}),
          comicAnnotationsProvider.overrideWithValue(
            ComicAnnotations(
              favorites: const FavoritesSnapshot(),
              history: const [],
              loading: false,
            ),
          ),
        ],
        child: const MaterialApp(home: LocalComicsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openChapters(WidgetTester tester) async {
    await tester.longPress(find.text('Downloaded book'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看章节'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseDelete(WidgetTester tester) async {
    await tester.tap(find.byTooltip('操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
      isNull,
    );
  }

  testWidgets('long press opens text-only context menu with download detail', (
    tester,
  ) async {
    await mount(tester);
    expect(find.byTooltip('多选'), findsOneWidget);
    expect(find.byTooltip('导入漫画'), findsNothing);
    await tester.longPress(find.text('Downloaded book'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1'), findsNothing);
    final items = find.byType(PopupMenuItem<String>);
    expect(
      tester.widgetList<PopupMenuItem<String>>(items).map((i) => i.value),
      ['chapters', 'detail', 'favorite', 'export', 'delete'],
    );
    expect(
      find.descendant(of: items, matching: find.byType(Icon)),
      findsNothing,
    );
  });

  testWidgets('imported context menu omits online detail', (tester) async {
    await mount(tester, imported: true);
    await tester.longPress(find.text('Imported book'));
    await tester.pumpAndSettle();
    expect(find.text('查看章节'), findsOneWidget);
    expect(find.text('跳转详情'), findsNothing);
  });

  testWidgets(
    'comic selection never expands chapters and deletes the entire comic',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byTooltip('多选'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(_comic.identity.key)).first);
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      expect(find.byTooltip('展开章节'), findsNothing);
      expect(find.text('Chapter 1'), findsNothing);
      await chooseDelete(tester);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(downloads.deleted, {'download-1', 'download-2', 'download-3'});
      expect(find.byType(LocalComicsPage), findsOneWidget);
      expect(find.text('Downloaded book'), findsNothing);
    },
  );

  testWidgets(
    'chapter menu exports and deletes without favorites; partial deletion stays',
    (tester) async {
      await mount(tester);
      await openChapters(tester);
      expect(find.byType(LocalChaptersPage), findsOneWidget);
      await tester.longPress(find.text('Chapter 2'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsNothing);
      expect(find.text('阅读'), findsOneWidget);
      expect(find.text('导出'), findsOneWidget);
      expect(find.text('添加到收藏'), findsNothing);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(downloads.deleted, {'download-2'});
      expect(find.byType(LocalChaptersPage), findsOneWidget);
      expect(find.text('Chapter 2'), findsNothing);
      expect(find.text('Chapter 1'), findsOneWidget);
      expect(find.byTooltip('取消选择'), findsNothing);
    },
  );

  testWidgets('deleting the last chapters returns to local page', (
    tester,
  ) async {
    await mount(tester);
    await openChapters(tester);
    await tester.tap(find.byTooltip('多选'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('全选'));
    await tester.pumpAndSettle();
    await chooseDelete(tester);
    expect(find.text('删除全部 3 个章节并移除本地漫画？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalChaptersPage), findsNothing);
    expect(find.text('本地'), findsOneWidget);
    expect(find.text('Downloaded book'), findsNothing);
  });

  testWidgets('failed chapter deletion preserves selection and page', (
    tester,
  ) async {
    downloads.failDelete = true;
    await mount(tester);
    await openChapters(tester);
    await tester.tap(find.byTooltip('多选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chapter 1'));
    await tester.pumpAndSettle();
    await chooseDelete(tester);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.byType(LocalChaptersPage), findsOneWidget);
    expect(find.text('已选 1'), findsOneWidget);
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.textContaining('Deletion rejected'), findsOneWidget);
  });
}
