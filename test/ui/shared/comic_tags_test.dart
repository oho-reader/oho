import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/ui/shared/comic_list.dart';
import 'package:oho/ui/shared/comic_tags.dart';

const comic = ComicSummary(
  sourceId: 'fake',
  id: 'comic',
  title: 'Comic',
  tags: [
    ComicTag(kind: 'tag', name: '标签一'),
    ComicTag(kind: 'tag', name: '标签二'),
    ComicTag(kind: 'tag', name: '标签三'),
    ComicTag(kind: 'tag', name: '标签四'),
    ComicTag(kind: 'tag', name: '标签五'),
    ComicTag(kind: 'tag', name: '标签六'),
    ComicTag(kind: 'tag', name: '标签七'),
    ComicTag(kind: 'tag', name: '标签八'),
    ComicTag(kind: 'tag', name: '标签九'),
    ComicTag(kind: 'tag', name: '标签十'),
  ],
);

void expectTwoCompleteRows(WidgetTester tester) {
  final region = tester.getRect(find.byType(ComicTags));
  final visible = tester
      .widgetList<TagPill>(find.byType(TagPill))
      .map((pill) => tester.getRect(find.widgetWithText(TagPill, pill.text)))
      .where((rect) => rect.overlaps(region))
      .toList();
  expect(visible.map((rect) => rect.top).toSet(), hasLength(2));
  for (final rect in visible) {
    expect(
      rect.bottom,
      lessThanOrEqualTo(region.bottom + .01),
      reason: 'A visible tag must not be clipped midway through a row',
    );
  }
}

void main() {
  testWidgets(
    'Compact tags show exactly two complete rows without a third-row sliver',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 220, child: ComicTags(comic: comic)),
              ),
            ),
          ),
        ),
      );
      expectTwoCompleteRows(tester);
    },
  );

  for (final scale in [0.85, 1.5, 2.0]) {
    testWidgets('Two-row limit respects text scale $scale and RTL layout', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const Directionality(
                  textDirection: TextDirection.rtl,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(width: 220, child: ComicTags(comic: comic)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expectTwoCompleteRows(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Favorite list reserves both tag rows between a two-line title and date',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ComicList(
                entries: [
                  ComicListEntry(
                    id: 'comic',
                    title: '很长的漫画标题需要显示两行而不是一行',
                    cover: const SizedBox(width: 96, height: 128),
                    onOpen: null,
                    subtitle: const ComicTags(comic: comic),
                    footer: const Text(
                      '2026-10-30 | 来源',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expectTwoCompleteRows(tester);
      expect(tester.takeException(), isNull);
    },
  );
}
