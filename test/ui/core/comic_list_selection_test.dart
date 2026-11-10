import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/comics/annotations.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/list/list.dart';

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
