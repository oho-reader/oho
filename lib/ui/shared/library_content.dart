import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../services/comics/comics.dart';
import '../comic_detail/comic_detail_page.dart';
import 'comic_cover.dart';

/// Presentation adapter for covers, navigation and user feedback.
class LibraryContent {
  bool _opening = false;

  Widget cover(
    ComicsService? content,
    ComicIdentity identity, {
    ComicSummary? summary,
  }) => identity.source == 'local'
      ? ChapterCover(chapter: content?.cachedChapter(identity))
      : ComicThumbnail(
          content: content,
          summary:
              summary ??
              ComicSummary(
                sourceId: identity.source,
                id: identity.id,
                title: identity.id,
              ),
        );

  Future<void> open(
    BuildContext context,
    WidgetRef ref,
    ComicsService? content,
    ComicIdentity identity, {
    String? title,
    ComicSummary? summary,
  }) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    final navigation = ReadingNavigation(
      history: ref.read(historyProvider),
      readLater: ref.read(readLaterProvider),
    );
    try {
      if (identity.source != 'local') {
        final resolved =
            summary ?? (await content?.detailsByIdentity(identity))?.summary;
        if (!context.mounted) return;
        await openComicDetail(
          context,
          resolved ??
              ComicSummary(
                sourceId: identity.source,
                id: identity.id,
                title: title ?? identity.id,
              ),
        );
        return;
      }
      final chapter = await content?.availableChapter(identity);
      if (!context.mounted) return;
      if (chapter == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('漫画内容不可用')));
        return;
      }
      await navigation.open(
        context,
        comic: identity,
        loadChapter: (id) => content.chapter(identity, id),
        summary: ComicSummary(
          sourceId: identity.source,
          id: identity.id,
          title: title ?? chapter.title,
        ),
        chapterDirectory: content!.directory(identity),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    } finally {
      _opening = false;
    }
  }
}
