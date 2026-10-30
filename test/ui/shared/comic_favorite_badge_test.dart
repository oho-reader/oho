import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/ui/shared/comic_list.dart';

void main() {
  for (final grid in [false, true]) {
    testWidgets(
      '${grid ? 'Grid' : 'List'} favorite marker uses bookmark and theme colors',
      (tester) async {
        final colors = ColorScheme.fromSeed(seedColor: Colors.purple).copyWith(
          primary: const Color(0xff8627a0),
          onPrimary: const Color(0xffffe4a0),
        );
        final entries = [
          ComicListEntry(
            id: 'comic',
            title: 'Comic',
            onOpen: null,
            isFavorite: true,
            coverLabel: '1/58',
            cover: const SizedBox(width: 96, height: 128),
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(colorScheme: colors),
            home: Scaffold(
              body: grid
                  ? ComicGrid(entries: entries)
                  : ComicList(entries: entries),
            ),
          ),
        );
        final bookmark = find.byIcon(Icons.bookmark);
        expect(bookmark, findsOneWidget);
        expect(find.byIcon(Icons.favorite), findsNothing);
        expect(tester.widget<Icon>(bookmark).color, colors.onPrimary);
        final background = tester.widget<DecoratedBox>(
          find
              .ancestor(of: bookmark, matching: find.byType(DecoratedBox))
              .first,
        );
        expect((background.decoration as BoxDecoration).color, colors.primary);
        final progress = tester.widget<Text>(find.text('1/58'));
        expect(progress.style?.color, colors.onPrimary);
      },
    );
  }
}
