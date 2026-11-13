import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_list.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';

const _entry = ComicListEntry(
  id: 'comic',
  title: 'Comic title',
  cover: SizedBox(),
  onOpen: null,
  chapters: [
    ComicChapterSelection('first', 'First chapter'),
    ComicChapterSelection('second', 'Second chapter'),
  ],
);

Future<void> _mount(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      comicAnnotationsProvider.overrideWithValue(
        ComicAnnotations(
          favorites: const FavoritesSnapshot(),
          history: const [],
          loading: false,
        ),
      ),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  ),
);

void _expectNoSelectionControls() {
  expect(find.byType(Checkbox), findsNothing);
  expect(find.byIcon(Icons.check_circle), findsNothing);
  expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
}

void main() {
  for (final grid in [false, true]) {
    testWidgets(
      '${grid ? 'grid' : 'list'} renders caller-prepared entries without a provider scope',
      (tester) async {
        const entry = ComicListEntry(
          id: 'prepared',
          identity: ComicIdentity('site', 'prepared'),
          title: 'Prepared comic',
          cover: SizedBox(),
          onOpen: null,
          isFavorite: true,
          coverLabel: 'Saved progress',
          footer: 'Source unavailable',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: grid
                  ? const ComicGrid(entries: [entry])
                  : const ComicList(entries: [entry]),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          tester
              .widget<ComicListItemContent>(find.byType(ComicListItemContent))
              .entry,
          same(entry),
        );
        expect(find.byIcon(Icons.bookmark), findsOneWidget);
        expect(find.text('Saved progress'), findsOneWidget);
        expect(find.text('Source unavailable'), findsOneWidget);
      },
    );
  }

  for (final hasHeader in [true, false]) {
    testWidgets(
      'selection replaces ${hasHeader ? 'folder header' : 'app bar'} without shifting the list',
      (tester) async {
        Widget header(Widget toolbar) => Column(
          children: [
            toolbar,
            const SizedBox(height: 48, child: Text('Search field')),
          ],
        );
        await _mount(
          tester,
          ComicListPage(
            title: '收藏',
            entries: const [
              ComicListEntry(
                id: 'one',
                title: 'First comic',
                cover: SizedBox(),
                onOpen: null,
              ),
            ],
            header: hasHeader
                ? header(
                    const SizedBox(
                      height: 48,
                      child: Row(children: [Text('Folder name')]),
                    ),
                  )
                : null,
            selectionHeaderBuilder: hasHeader ? header : null,
            actions: [
              IconButton(
                tooltip: 'Settings',
                onPressed: () {},
                icon: const Icon(Icons.settings),
              ),
            ],
            onDelete: (_) async {},
            deleteTitle: (_) => 'Delete',
            deleteMessage: '',
          ),
        );
        final originalRect = tester.getRect(find.byType(ComicListItem));
        final titleRect = tester.getRect(find.text('收藏'));
        await tester.tap(find.byTooltip('多选'));
        await tester.pumpAndSettle();
        expect(find.text('已选 0'), findsOneWidget);
        await tester.tap(find.byType(ComicListItem));
        await tester.pumpAndSettle();
        expect(find.text('已选 1'), findsOneWidget);
        expect(find.text('Folder name'), findsNothing);
        expect(tester.getRect(find.byType(ComicListItem)), originalRect);
        if (hasHeader) {
          expect(tester.getRect(find.text('收藏')), titleRect);
          expect(find.byTooltip('Settings'), findsOneWidget);
          expect(find.text('Search field'), findsOneWidget);
          expect(
            tester.getTopLeft(find.text('已选 1')).dy,
            greaterThan(tester.getBottomLeft(find.byType(AppBar)).dy),
          );
        } else {
          expect(find.text('收藏'), findsNothing);
          expect(find.byTooltip('Settings'), findsNothing);
        }
        await tester.tap(find.byTooltip('取消选择'));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text('收藏')), titleRect);
        expect(tester.getRect(find.byType(ComicListItem)), originalRect);
        if (hasHeader) expect(find.text('Folder name'), findsOneWidget);
      },
    );
  }

  for (final grid in [false, true]) {
    testWidgets(
      '${grid ? 'grid' : 'list'} context actions target only the pressed entry',
      (tester) async {
        Set<String>? exported;
        Set<String>? favorited;
        ComicSummary? refreshed;
        var opened = false;
        const comic = ComicSummary(sourceId: 'site', id: 'one', title: 'First');
        await _mount(
          tester,
          ComicListPage(
            title: 'Comics',
            grid: grid,
            entries: [
              ComicListEntry(
                id: 'one',
                title: 'First',
                summary: comic,
                cover: const SizedBox(),
                onOpen: () => opened = true,
              ),
              const ComicListEntry(
                id: 'two',
                title: 'Second',
                cover: SizedBox(),
                onOpen: null,
              ),
            ],
            onDelete: (_) async {},
            deleteTitle: (_) => 'Delete?',
            deleteMessage: '',
            onExport: (ids) async => exported = ids,
            onAddToFavorites: (ids) async {
              favorited = ids;
              return true;
            },
            onRefreshInformation: (summary) async => refreshed = summary,
          ),
        );
        for (final label in ['阅读', '导出', '添加收藏', '刷新信息']) {
          await tester.longPress(find.byKey(const ValueKey('one')).first);
          await tester.pumpAndSettle();
          expect(find.text('已选 1'), findsNothing);
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(find.byTooltip('多选'), findsOneWidget);
        }
        expect(opened, isTrue);
        expect(exported, {'one'});
        expect(favorited, {'one'});
        expect(refreshed, same(comic));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('row selection only changes its background, not content layout', (
    tester,
  ) async {
    Future<void> mount({bool selecting = false, bool selected = false}) =>
        _mount(
          tester,
          ComicListItem(
            entry: _entry,
            selecting: selecting,
            selected: selected,
          ),
        );

    await mount();
    final contentRect = tester.getRect(find.byType(ComicListItemContent));
    final rowRect = tester.getRect(find.byType(ComicListItem));
    for (final selected in [false, true]) {
      await mount(selecting: true, selected: selected);
      expect(tester.getRect(find.byType(ComicListItemContent)), contentRect);
      expect(tester.getRect(find.byType(ComicListItem)), rowRect);
      final ink = tester.widget<Ink>(find.byType(Ink).first);
      final context = tester.element(find.byType(ComicListItem));
      expect(
        (ink.decoration as BoxDecoration?)?.color,
        selected ? Theme.of(context).colorScheme.secondaryContainer : null,
      );
      _expectNoSelectionControls();
    }
  });

  testWidgets('grid selection uses background without cover selection icons', (
    tester,
  ) async {
    final selectedIds = <String>{};
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, setState) => ComicGrid(
          entries: const [_entry],
          selectedIds: selectedIds,
          onSelect: (id) => setState(() {
            if (!selectedIds.add(id)) selectedIds.remove(id);
          }),
        ),
      ),
    );
    final tile = find.byKey(const ValueKey('comic'));
    final originalRect = tester.getRect(tile);
    for (final selected in [true, false]) {
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(selectedIds.contains('comic'), selected);
      expect(tester.getRect(tile), originalRect);
      expect(
        tester.widget<Material>(tile).color,
        selected
            ? Theme.of(tester.element(tile)).colorScheme.secondaryContainer
            : Colors.transparent,
      );
      _expectNoSelectionControls();
    }
  });

  testWidgets('expanded chapters toggle selection with background only', (
    tester,
  ) async {
    final selectedIds = <String>{};
    await _mount(
      tester,
      StatefulBuilder(
        builder: (context, setState) => ComicList(
          entries: const [_entry],
          selectedIds: selectedIds,
          expandedIds: const {'comic'},
          onSelect: (id) => setState(() {
            if (!selectedIds.add(id)) selectedIds.remove(id);
          }),
        ),
      ),
    );
    final chapter = find.byKey(const ValueKey('first'));
    final originalRect = tester.getRect(chapter);
    for (final selected in [true, false]) {
      await tester.tap(find.text('First chapter'));
      await tester.pumpAndSettle();
      expect(selectedIds.contains('first'), selected);
      expect(selectedIds.contains('second'), isFalse);
      final tile = tester.widget<ListTile>(chapter);
      expect(tile.selected, selected);
      expect(
        tile.selectedTileColor,
        Theme.of(tester.element(chapter)).colorScheme.secondaryContainer,
      );
      expect(tester.getRect(chapter), originalRect);
      _expectNoSelectionControls();
    }
    expect(find.byTooltip('收起章节'), findsOneWidget);
  });
}
