import 'dart:convert';

import '../../database/database.dart' as db;
import '../../database/repositories/history.dart';
import '../comics/comics.dart';
import '../reader/reader.dart';

class HistoryEntry {
  const HistoryEntry({
    required this.identity,
    required this.chapterId,
    required this.chapterNumber,
    required this.hasMultipleChapters,
    required this.title,
    this.comicTitle,
    this.coverUrl,
    this.snapshot,
    required this.pageCount,
    required this.position,
    required this.lastReadAt,
  });

  final ComicIdentity identity;
  final String chapterId;
  final int chapterNumber;
  final bool hasMultipleChapters;

  /// Chapter title, used by the reading-position description.
  final String title;
  final String? comicTitle;
  final String? coverUrl;
  final ComicSummary? snapshot;
  ComicSummary get summary =>
      snapshot ??
      ComicSummary(
        sourceId: identity.source,
        id: identity.id,
        title: comicTitle ?? title,
        coverUrl: coverUrl,
      );
  final int pageCount;
  final ReadingPosition position;
  final DateTime lastReadAt;

  String get source => identity.source;
  int get pageIndex => position.pageIndex;
  double get pageOffset => position.pageOffset;
  bool get completed => position.completed;

  String get progressLabel =>
      '${hasMultipleChapters ? '$chapterNumber · ' : ''}${pageIndex + 1}/$pageCount';
}

/// History and progress share one business record.
class History {
  History(this._repository);
  final HistoryRepository _repository;

  HistoryEntry _entry(db.HistoryEntry row) => HistoryEntry(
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
  }

  Future<void> delete(Iterable<ComicIdentity> comics) => _repository.delete(
    comics.map((comic) => (source: comic.source, id: comic.id)),
  );
}
