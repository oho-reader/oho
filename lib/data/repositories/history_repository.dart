import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';

/// HistoryRepository and progress share one business record.
class HistoryRepository {
  HistoryRepository(this._store, {this.log});
  final HistoryStore _store;
  final AppLog? log;
  bool _saveFailed = false;

  Stream<List<HistoryEntry>> watch() => _store.watch();
  Future<HistoryEntry?> find(ComicIdentity comic) => _store.find(comic);

  Future<void> save({
    required ComicIdentity comic,
    required String chapterId,
    required int chapterNumber,
    required bool hasMultipleChapters,
    required String title,
    ComicSummary? summary,
    required int pageCount,
    required ReadingPosition position,
  }) async {
    if (chapterNumber <= 0 ||
        (!hasMultipleChapters && chapterNumber != 1) ||
        pageCount <= 0 ||
        position.pageIndex < 0 ||
        position.pageIndex >= pageCount ||
        !position.pageOffset.isFinite ||
        position.pageOffset < 0 ||
        position.pageOffset > 1) {
      throw ArgumentError('无效的阅读位置');
    }
    final operation = log?.newOperation();
    final watch = Stopwatch()..start();
    final fields = <String, Object?>{
      'comicId': comic.id,
      'comicTitle': summary?.title,
      'chapterId': chapterId,
      'chapterTitle': title,
      'pageIndex': position.pageIndex,
      'pageOffset': position.pageOffset,
      'completed': position.completed,
      'pageCount': pageCount,
    };
    log?.record(
      LogLevel.info,
      'reading',
      'progress_save_started',
      policy: LogPolicy.diagnostic,
      operation: operation,
      sourceId: comic.source,
      fields: fields,
    );
    try {
      await _store.save(
        comic: comic,
        chapterId: chapterId,
        chapterNumber: chapterNumber,
        hasMultipleChapters: hasMultipleChapters,
        title: title,
        summary: summary,
        pageCount: pageCount,
        position: position,
      );
      if (_saveFailed) {
        log?.record(
          LogLevel.info,
          'reading',
          'progress_save_recovered',
          operation: operation,
          sourceId: comic.source,
          fields: fields,
        );
      }
      _saveFailed = false;
      log?.record(
        LogLevel.info,
        'reading',
        'progress_save_completed',
        policy: LogPolicy.diagnostic,
        operation: operation,
        sourceId: comic.source,
        fields: {...fields, 'durationMs': watch.elapsedMilliseconds},
      );
    } catch (error, stack) {
      log?.record(
        LogLevel.error,
        'reading',
        'progress_save_failed',
        operation: operation,
        sourceId: comic.source,
        fields: {...fields, 'durationMs': watch.elapsedMilliseconds},
        error: error,
        stack: stack,
      );
      _saveFailed = true;
      rethrow;
    }
  }

  Future<void> delete(Iterable<ComicIdentity> comics) => _store.delete(comics);
}
