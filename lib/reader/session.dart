import 'dart:async';

import '../content/comic_identity.dart';
import '../content/reading_chapter.dart';
import '../content/reading_position.dart';
import '../library/history.dart';
import '../local/catalog.dart';
import 'progress.dart';

/// Resolves identities without exposing source-specific files to callers.
class ReadingContent {
  ReadingContent._(this._local, this._comics);
  final LocalCatalog? _local;
  final Map<String, LocalComic> _comics;

  static Future<ReadingContent> load(LocalCatalog? local) async =>
      ReadingContent._(local, {
        for (final comic in await local?.list() ?? <LocalComic>[])
          comic.id: comic,
      });

  ReadingChapter? chapter(ComicIdentity identity) {
    final comic = identity.source == 'local' ? _comics[identity.id] : null;
    return comic == null ? null : _local!.chapter(comic);
  }

  Future<ReadingChapter?> availableChapter(ComicIdentity identity) async {
    final result = chapter(identity);
    if (result == null) return null;
    try {
      await result.readPage(0);
      return result;
    } catch (_) {
      return null;
    }
  }
}

/// A prepared reading session, independent of routes and Widget lifecycles.
class ReadingSession {
  ReadingSession._(this.chapter, this.position, this.progress);

  final ReadingChapter chapter;
  final ReadingPosition position;
  final ReadingProgress progress;

  static Future<ReadingSession> prepare({
    required ComicIdentity comic,
    required FutureOr<ReadingChapter> Function(String chapterId) loadChapter,
    required String firstChapterId,
    String? explicitChapterId,
    History? history,
    void Function(Object error)? onSaveError,
  }) async {
    final previous = await history?.find(comic);
    final chapterId =
        explicitChapterId ?? previous?.chapterId ?? firstChapterId;
    final chapter = await loadChapter(chapterId);
    final position =
        explicitChapterId == null && previous?.chapterId == chapterId
        ? previous!.position
        : const ReadingPosition();
    return ReadingSession._(
      chapter,
      position,
      ReadingProgress(
        save: (position) async {
          await history?.save(
            comic: comic,
            chapterId: chapterId,
            title: chapter.title,
            pageCount: chapter.pageCount,
            position: position,
          );
        },
        onError: onSaveError,
      ),
    );
  }
}
