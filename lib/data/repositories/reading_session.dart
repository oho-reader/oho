import 'dart:async';

import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/reading_progress.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/source.dart';

/// A prepared reading session, independent of routes and Widget lifecycles.
/// Owns chapter selection and history lookup; preparation never saves progress.
class ReadingSession {
  ReadingSession._(this.chapterId, this.chapter, this.position, this.progress);

  final String chapterId;
  final ChapterContent chapter;
  final ReadingPosition position;
  final ReadingProgressWriter progress;

  static Future<ReadingSession> prepare({
    required ComicIdentity comic,
    ComicSummary? summary,
    required FutureOr<ChapterContent> Function(String chapterId) loadChapter,
    required ChapterDirectory directory,
    String? explicitChapterId,
    int? explicitPageIndex,
    ReadingResumePolicy resumePolicy = ReadingResumePolicy.requireSavedChapter,
    HistoryRepository? history,
    void Function(Object error)? onSaveError,
  }) async {
    final previous = explicitChapterId == null
        ? await history?.find(comic)
        : null;
    var candidate = summary?.readingMode == 'gallery'
        ? galleryChapterId
        : explicitChapterId ?? previous?.chapterId;
    if (explicitChapterId == null &&
        previous != null &&
        resumePolicy == ReadingResumePolicy.firstAvailableChapter) {
      // The supplied directory contains downloaded chapters only. Decide from
      // membership, not load failures: damaged files must never trigger fallback.
      await directory.loadAll();
      if (!directory.items.any((chapter) => chapter.id == candidate)) {
        candidate = null;
      }
    }
    final chapterId = candidate ?? await directory.first();
    if (explicitPageIndex != null) await directory.requireChapter(chapterId);
    final restoring = previous != null && previous.chapterId == chapterId;
    final ChapterContent chapter;
    try {
      chapter = await loadChapter(chapterId);
    } on SourceException catch (error) {
      if (restoring &&
          resumePolicy == ReadingResumePolicy.requireSavedChapter &&
          error.code == 'notFound') {
        throw const SourceException('notFound', '历史章节已失效，请重新选择章节');
      }
      rethrow;
    }
    if (explicitPageIndex != null &&
        (explicitPageIndex < 0 || explicitPageIndex >= chapter.pageCount)) {
      throw const SourceException('invalidData', '缩略图阅读页超出范围');
    }
    final chapterPosition = chapterId == galleryChapterId
        ? (number: 1, hasMultipleChapters: false)
        : await directory.chapterPosition(chapterId);
    final position = explicitPageIndex != null
        ? ReadingPosition(pageIndex: explicitPageIndex)
        : restoring
        ? previous.position
        : const ReadingPosition();
    return ReadingSession._(
      chapterId,
      chapter,
      position,
      ReadingProgressWriter(
        save: (position) async {
          await history?.save(
            comic: comic,
            chapterId: chapterId,
            chapterNumber: chapterPosition.number,
            hasMultipleChapters: chapterPosition.hasMultipleChapters,
            title: chapterId == galleryChapterId
                ? chapter.title
                : directory.items
                      .firstWhere((item) => item.id == chapterId)
                      .title,
            summary: summary,
            pageCount: chapter.pageCount,
            position: position,
          );
        },
        onError: onSaveError,
      ),
    );
  }
}
