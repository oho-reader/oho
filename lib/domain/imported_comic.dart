import 'package:oho/domain/comic.dart';

class ImportedChapterInfo {
  const ImportedChapterInfo({
    required this.id,
    required this.title,
    required this.pageCount,
  });

  final String id;
  final String title;
  final int pageCount;

  ImportedChapterInfo.fromJson(Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      pageCount = data['pageCount'] as int;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'pageCount': pageCount,
  };
}

class ImportedComic {
  const ImportedComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
    required this.chapters,
  });

  final String id;
  final String title;
  final int pageCount;
  final DateTime importedAt;
  final List<ImportedChapterInfo> chapters;

  ComicSummary get summary =>
      ComicSummary(sourceId: 'local', id: id, title: title);
}
