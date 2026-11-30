import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comic_detail_header.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';

class _Comics extends ComicRepository {
  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory((_) async => {'items': [], 'nextCursor': null});
}

void main() {
  for (final count in [null, 0, 42]) {
    testWidgets(
      'comment button shows ${count ?? 'fallback'} and remains usable',
      (tester) async {
        final controller = ComicDetailViewModel(
          _Comics(),
          ComicSummary(
            sourceId: 'site',
            id: 'comic',
            title: 'Comic',
            readingMode: 'gallery',
            commentCount: count,
          ),
          null,
          null,
        )..canComment = true;
        addTearDown(controller.dispose);
        var opened = false;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ComicDetailHeader(
                    controller: controller,
                    previous: null,
                    isFavorite: false,
                    queued: false,
                    queueReady: true,
                    favoritesReady: true,
                    canDownload: false,
                    historyLoading: false,
                    editingReadLater: false,
                    editingFavorite: false,
                    cover: const ComicCover(),
                    informationKey: 'information',
                    onCover: () {},
                    onReadLater: () {},
                    onFavorite: () {},
                    onComments: () => opened = true,
                    onDownload: () {},
                    onRead: () {},
                    onReadFromBeginning: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final label = count?.toString() ?? '评论';
        expect(find.widgetWithText(OutlinedButton, label), findsOneWidget);
        if (count != null) expect(find.text('评论'), findsNothing);
        await tester.tap(find.widgetWithText(OutlinedButton, label));
        expect(opened, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
