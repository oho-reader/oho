import 'package:flutter/material.dart';

import '../content/reading_position.dart';
import '../database/app_database.dart';
import '../local/storage/store.dart';
import '../preferences/reader/preferences.dart';
import '../reader/navigation/reading_navigation.dart';
import 'history/store.dart';

/// Resolves stored library identities to their available reading content.
/// Favorites and history keep their records even when content is unavailable.
class LibraryContent {
  LibraryContent._(this._localComics, this._localById, this._navigation);

  final LocalComicStore? _localComics;
  final Map<String, LocalComic> _localById;
  final ReadingNavigation _navigation;
  bool _opening = false;

  static Future<LibraryContent> load({
    LocalComicStore? localComics,
    required ReaderPreferences preferences,
    HistoryStore? history,
  }) async {
    final comics = await localComics?.list() ?? <LocalComic>[];
    return LibraryContent._(localComics, {
      for (final comic in comics) comic.id: comic,
    }, ReadingNavigation(preferences: preferences, history: history));
  }

  LocalComic? _localComic(ComicIdentity identity) =>
      identity.source == 'local' ? _localById[identity.id] : null;

  ImageProvider? cover(ComicIdentity identity) {
    final comic = _localComic(identity);
    return comic == null
        ? null
        : FileImage(_localComics!.chapter(comic).pageFile(0));
  }

  /// Owns the opening guard through route disposal and progress persistence.
  Future<void> open(BuildContext context, ComicIdentity identity) async {
    if (_opening || !context.mounted) return;
    _opening = true;
    try {
      final comic = _localComic(identity);
      if (comic == null) {
        _unavailable(context);
        return;
      }
      final chapter = _localComics!.chapter(comic);
      if (!await chapter.pageFile(0).exists()) {
        if (context.mounted) _unavailable(context);
        return;
      }
      if (!context.mounted) return;
      await _navigation.open(
        context,
        comic: identity,
        firstChapterId: 'main',
        // Persisted local comics currently contain exactly one chapter.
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

  void _unavailable(BuildContext context) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('漫画内容不可用')));
  }
}
