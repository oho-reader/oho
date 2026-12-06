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
  Stream<Set<String>> watchKeys() => _store.watchKeys();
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
        log?.info(
          'reading',
          'Reading progress save recovered',
          sourceId: comic.source,
        );
      }
      _saveFailed = false;
    } catch (error, stack) {
      log?.error(
        'reading',
        'Save reading progress failed',
        sourceId: comic.source,
        fields: {'comicId': comic.id, 'chapterId': chapterId},
        error: error,
        stack: stack,
      );
      _saveFailed = true;
      rethrow;
    }
  }

  Future<void> delete(Iterable<ComicIdentity> comics) => _store.delete(comics);
}
