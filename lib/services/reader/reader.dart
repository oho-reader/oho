import 'dart:async';

import '../../models/history/history.dart';
import '../../models/reader/reader.dart';
import '../../models/sources/api.dart';
import '../comics/comics.dart';

export '../../models/reader/reader.dart';

/// One chapter's progress-saving protocol, independent of Flutter lifecycles.
/// Callers report displayed positions and flush on suspension, detachment or exit.
class ReadingProgress {
  ReadingProgress({required this._save, this._onError});

  final Future<void> Function(ReadingPosition) _save;
  final void Function(Object error)? _onError;
  bool _failed = false;
  ReadingPosition? _lastPosition;
  ReadingPosition? _pendingPosition;
  Timer? _timer;
  Future<void> _saved = Future.value();

  void report(ReadingPosition position) {
    final previous = _lastPosition;
    if (previous != null &&
        previous.pageIndex == position.pageIndex &&
        (previous.pageOffset - position.pageOffset).abs() < 0.0001 &&
        previous.completed == position.completed) {
      return;
    }
    _lastPosition = position;
    _pendingPosition = position;
    _timer?.cancel();
    if (previous == null) {
      flush();
    } else {
      _timer = Timer(const Duration(milliseconds: 300), flush);
    }
  }

  /// Queues the latest position immediately and waits for all queued writes.
  /// Repeated flushes never save the same pending position twice.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final position = _pendingPosition;
    _pendingPosition = null;
    if (position != null) {
      _saved = _saved.then((_) async {
        try {
          await _save(position);
          _failed = false;
        } catch (error) {
          if (!_failed) {
            _failed = true;
            _onError?.call(error);
          }
        }
      });
    }
    return _saved;
  }
}

/// A prepared reading session, independent of routes and Widget lifecycles.
/// Owns chapter selection and history lookup; preparation never saves progress.
class ReadingSession {
  ReadingSession._(this.chapterId, this.chapter, this.position, this.progress);

  final String chapterId;
  final ReadingChapter chapter;
  final ReadingPosition position;
  final ReadingProgress progress;

  static Future<ReadingSession> prepare({
    required ComicIdentity comic,
    ComicSummary? summary,
    required FutureOr<ReadingChapter> Function(String chapterId) loadChapter,
    required ComicDirectoryService directory,
    String? explicitChapterId,
    int? explicitPageIndex,
    ReadingResumePolicy resumePolicy = ReadingResumePolicy.requireSavedChapter,
    History? history,
    void Function(Object error)? onSaveError,
  }) async {
    final previous = explicitChapterId == null
        ? await history?.find(comic)
        : null;
    var candidate = summary?.readingMode == 'gallery'
        ? ComicsService.galleryUnitId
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
    final ReadingChapter chapter;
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
    final chapterPosition = chapterId == ComicsService.galleryUnitId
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
      ReadingProgress(
        save: (position) async {
          await history?.save(
            comic: comic,
            chapterId: chapterId,
            chapterNumber: chapterPosition.number,
            hasMultipleChapters: chapterPosition.hasMultipleChapters,
            title: chapter.title,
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
