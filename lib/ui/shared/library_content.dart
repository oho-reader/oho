import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/comics.dart';
import '../comic_detail/comic_detail_page.dart';
import 'comic_cover.dart';

/// Presentation adapter for covers, navigation and user feedback.
class LibraryContent {
  bool _opening = false;

  Widget cover(
    Comics? content,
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
    Comics? content,
    ComicIdentity identity, {
    String? title,
  }) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    final navigation = ReadingNavigation(
      history: ref.read(historyProvider),
      readLater: ref.read(readLaterProvider),
    );
    try {
      if (identity.source != 'local') {
        await openComicDetail(
          context,
          ComicSummary.fromJson(identity.source, {
            'id': identity.id,
            'title': title ?? identity.id,
          }),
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
        firstChapterId: 'main',
        loadChapter: (_) => chapter,
        summary: ComicSummary(
          sourceId: identity.source,
          id: identity.id,
          title: title ?? chapter.title,
        ),
        chapterDirectory: content?.directory(identity),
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
