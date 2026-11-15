import 'dart:convert';

import 'package:oho/domain/comic.dart';

/// A page reference survives expiring source URLs and reader cache eviction.
class ImageFavorite {
  const ImageFavorite({
    required this.comic,
    required this.chapterId,
    required this.chapterTitle,
    required this.pageIndex,
    required this.addedAt,
  });

  final ComicSummary comic;
  final String chapterId;
  final String chapterTitle;
  final int pageIndex;
  final DateTime addedAt;
  String get key =>
      jsonEncode([comic.sourceId, comic.id, chapterId, pageIndex]);
  String get caption => '$chapterTitle · 第 ${pageIndex + 1} 页';

  Map<String, Object?> toJson() => {
    'comic': comic.toJson(),
    'source': comic.sourceId,
    'chapterId': chapterId,
    'chapterTitle': chapterTitle,
    'pageIndex': pageIndex,
    'addedAt': addedAt.toUtc().toIso8601String(),
  };

  factory ImageFavorite.fromJson(Map data) {
    final source = data['source'] as String;
    final comic = ComicSummary.fromJson(source, data['comic'] as Map);
    final chapter = data['chapterId'] as String;
    final title = data['chapterTitle'] as String;
    final page = data['pageIndex'] as int;
    final time = DateTime.parse(data['addedAt'] as String);
    if (source.isEmpty ||
        source == 'local' ||
        source.length > 1024 ||
        comic.id.isEmpty ||
        comic.id.length > 4096 ||
        comic.title.isEmpty ||
        chapter.isEmpty ||
        chapter.length > 4096 ||
        title.length > 4096 ||
        page < 0 ||
        page > 1000000 ||
        time.millisecondsSinceEpoch < 0) {
      throw const FormatException('无效的图片收藏');
    }
    return ImageFavorite(
      comic: comic,
      chapterId: chapter,
      chapterTitle: title,
      pageIndex: page,
      addedAt: time,
    );
  }
}
