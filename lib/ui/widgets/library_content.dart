import 'package:flutter/material.dart';

import '../../app/navigation.dart';
import '../../content/comic_identity.dart';
import '../../library/history.dart';
import '../../local/catalog.dart';
import '../../preferences/reader.dart';
import '../../reader/session.dart';
import 'comic_cover.dart';

/// Adapts resolved content to covers, navigation and user feedback.
class LibraryContent {
  LibraryContent._(this._content, this._navigation);
  final ReadingContent _content;
  final ReadingNavigation _navigation;
  bool _opening = false;

  static Future<LibraryContent> load({
    LocalCatalog? localComics,
    required ReaderPreferences preferences,
    History? history,
  }) async => LibraryContent._(
    await ReadingContent.load(localComics),
    ReadingNavigation(preferences: preferences, history: history),
  );

  Widget cover(ComicIdentity identity) =>
      ChapterCover(chapter: _content.chapter(identity));

  Future<void> open(BuildContext context, ComicIdentity identity) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    try {
      final chapter = await _content.availableChapter(identity);
      if (!context.mounted) return;
      if (chapter == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('漫画内容不可用')));
        return;
      }
      await _navigation.open(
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
