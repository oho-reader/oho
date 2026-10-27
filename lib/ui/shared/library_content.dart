import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/comics.dart';
import 'comic_cover.dart';

/// Presentation adapter for covers, navigation and user feedback.
class LibraryContent {
  bool _opening = false;

  Widget cover(ReadingContent? content, ComicIdentity identity) =>
      ChapterCover(chapter: content?.chapter(identity));

  Future<void> open(
    BuildContext context,
    WidgetRef ref,
    ReadingContent? content,
    ComicIdentity identity,
  ) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    final navigation = ReadingNavigation(history: ref.read(historyProvider));
    try {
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
