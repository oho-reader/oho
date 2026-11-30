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
    for (final liked in [false, true]) {
      testWidgets('like button count $count and state $liked', (tester) async {
        const summary = ComicSummary(
          sourceId: 'site',
          id: 'comic',
          title: 'Comic',
          readingMode: 'gallery',
        );
        final controller = ComicDetailViewModel(_Comics(), summary, null, null)
          ..canLike = true
          ..canComment = true
          ..details = ComicDetails(summary, likesCount: count, isLiked: liked);
        addTearDown(controller.dispose);
        var taps = 0;
        Widget header() => ComicDetailHeader(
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
          informationKey: 'info',
          onCover: () {},
          onReadLater: () {},
          onFavorite: () {},
          onLike: () => taps++,
          onComments: () {},
          onDownload: () {},
          onRead: () {},
          onReadFromBeginning: () {},
        );
        Future<void> render() async {
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                home: Scaffold(body: SingleChildScrollView(child: header())),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await render();
        final button = find.widgetWithIcon(
          OutlinedButton,
          liked ? Icons.favorite : Icons.favorite_border,
        );
        expect(button, findsOneWidget);
        expect(
          find.descendant(
            of: button,
            matching: find.text(count?.toString() ?? '点赞'),
          ),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(button).dx,
          lessThan(
            tester.getTopLeft(find.widgetWithText(OutlinedButton, '评论')).dx,
          ),
        );
        await tester.tap(button);
        expect(taps, 1);
        controller.liking = true;
        await render();
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        controller.liking = false;
        controller.details = ComicDetails(
          summary,
          isLiked: true,
          canUnlike: false,
        );
        await render();
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithIcon(OutlinedButton, Icons.favorite),
              )
              .onPressed,
          isNull,
        );
        controller.canLike = false;
        await render();
        expect(find.byIcon(Icons.favorite), findsNothing);
        expect(find.byIcon(Icons.favorite_border), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
