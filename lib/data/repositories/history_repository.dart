import 'dart:convert';

import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';

/// HistoryRepository and progress share one business record.
class HistoryRepository {
  HistoryRepository(this._repository, {this.log});
  final HistoryStore _repository;
  final AppLog? log;
  bool _saveFailed = false;

  HistoryEntry _entry(StoredHistoryEntry row) => HistoryEntry(
    identity: ComicIdentity(row.source, row.comicId),
    chapterId: row.chapterId,
    chapterNumber: row.chapterNumber,
    hasMultipleChapters: row.hasMultipleChapters,
    title: row.title,
    comicTitle: row.comicTitle,
    coverUrl: row.coverUrl,
    snapshot: row.summaryJson == null
        ? null
        : ComicSummary.fromJson(
            row.source,
            jsonDecode(row.summaryJson!) as Map,
          ),
    pageCount: row.pageCount,
    position: ReadingPosition(
      pageIndex: row.pageIndex,
      pageOffset: row.pageOffset,
      completed: row.completed,
    ),
    lastReadAt: DateTime.fromMicrosecondsSinceEpoch(row.lastReadAtMicros),
  );

  Stream<List<HistoryEntry>> watch() =>
      _repository.watch().map((rows) => rows.map(_entry).toList());

  Future<HistoryEntry?> find(ComicIdentity comic) async {
    final row = await _repository.find(comic.source, comic.id);
    return row == null ? null : _entry(row);
  }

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
      final snapshotJson = summary == null
          ? (await _repository.find(comic.source, comic.id))?.summaryJson
          : jsonEncode(summary.toJson());
      await _repository.save(
        source: comic.source,
        comicId: comic.id,
        chapterId: chapterId,
        chapterNumber: chapterNumber,
        hasMultipleChapters: hasMultipleChapters,
        title: title,
        comicTitle: summary?.title,
        coverUrl: summary?.coverUrl,
        summaryJson: snapshotJson,
        pageCount: pageCount,
        pageIndex: position.pageIndex,
        pageOffset: position.pageOffset,
        completed: position.completed,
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

  Future<void> delete(Iterable<ComicIdentity> comics) => _repository.delete(
    comics.map((comic) => (source: comic.source, id: comic.id)),
  );
}
