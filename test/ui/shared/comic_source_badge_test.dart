import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';
import 'package:oho/ui/shared/comic_list.dart';

void main() {
  for (final grid in [false, true]) {
    for (final (caseName, title) in [
      ('short', 'Short title'),
      ('newline', 'First line\nA longer second line'),
      ('wrapped', '这是一部标题很长的漫画，应该换行并且在两行后显示省略号。' * 3),
      ('tiny', 'X'),
    ]) {
      for (final scale in [1.0, 1.3]) {
        for (final metadata in [false, true]) {
          testWidgets(
            '${grid ? 'grid' : 'list'} source alignment / $caseName / $scale / metadata $metadata',
            (tester) async {
              tester.view.physicalSize = const Size(400, 800);
              tester.view.devicePixelRatio = 1;
              addTearDown(tester.view.resetPhysicalSize);
              addTearDown(tester.view.resetDevicePixelRatio);
              final entries = [
                ComicListEntry(
                  id: 'comic',
                  title: title,
                  cover: const SizedBox(width: 96, height: 128),
                  onOpen: null,
                  subtitle: const Text('tag'),
                  footer: ComicSourceFooter(
                    name: 'LANraragi',
                    metadata: metadata
                        ? const Text(
                            '第1章-第28页',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                  ),
                ),
              ];
              await tester.pumpWidget(
                MaterialApp(
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: grid
                        ? ComicGrid(entries: entries)
                        : ComicList(entries: entries),
                  ),
                ),
              );
              final source = tester.getRect(find.byType(ComicSourceBadge));
              final right = grid
                  ? tester.getRect(find.byKey(const ValueKey('comic'))).right
                  : 400.0 - 24;
              expect(source.right, closeTo(right, 0.01));
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }
  testWidgets('alignment updates after selection and title changes', (
    tester,
  ) async {
    for (final selected in [false, true, false]) {
      final title = selected
          ? 'A changed title that wraps onto another line'
          : 'Title';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ComicList(
              selectedIds: selected ? {'chapter'} : null,
              entries: [
                ComicListEntry(
                  id: 'comic',
                  title: title,
                  cover: const SizedBox(width: 96, height: 128),
                  onOpen: null,
                  chapters: const [
                    ComicChapterSelection('chapter', 'One'),
                    ComicChapterSelection('second', 'Two'),
                  ],
                  footer: const ComicSourceFooter(name: 'LANraragi'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(
        tester.getRect(find.byType(ComicSourceBadge)).right,
        closeTo(
          selected
              ? tester
                    .getTopLeft(
                      find.widgetWithIcon(IconButton, Icons.expand_more),
                    )
                    .dx
              : tester.view.physicalSize.width / tester.view.devicePixelRatio -
                    24,
          0.01,
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });

  for (final metadata in [null, '第1章-第28页']) {
    testWidgets('source footer is right aligned with metadata $metadata', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: ComicSourceFooter(
                  name: 'LANraragi',
                  metadata: metadata == null ? null : Text(metadata),
                ),
              ),
            ),
          ),
        ),
      );
      final footer = tester.getRect(find.byType(ComicSourceFooter));
      final badge = tester.getRect(find.byType(ComicSourceBadge));
      expect(badge.right, footer.right);
      expect(badge.bottom, footer.bottom);
      if (metadata != null) {
        final info = tester.getRect(find.text(metadata));
        expect(info.left, footer.left);
        expect(info.bottom, footer.bottom);
        expect(info.right, lessThan(badge.left));
      }
      expect(tester.takeException(), isNull);
    });
  }
  for (final name in ['LANraragi', 'LANraragi Server']) {
    testWidgets('$name is not truncated when space is available', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: ComicSourceBadge(name: name)),
          ),
        ),
      );
      final label = tester.renderObject<RenderParagraph>(find.text(name));
      expect(label.didExceedMaxLines, isFalse);
    });
  }
}
