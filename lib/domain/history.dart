import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';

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
