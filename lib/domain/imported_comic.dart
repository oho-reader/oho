import 'package:oho/domain/comic.dart';
import 'package:oho/domain/comic_metadata.dart';

class ImportedChapterInfo {
  const ImportedChapterInfo({
    required this.id,
    required this.title,
    required this.pageCount,
    this.fileId,
  });

  final String id;
  final String title;
  final int pageCount;
  final String? fileId;

  ImportedChapterInfo.fromJson(Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      pageCount = data['pageCount'] as int,
      fileId = data['fileId'] as String?;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'pageCount': pageCount,
    'fileId': ?fileId,
  };
}

class ImportedComic {
  const ImportedComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
    required this.chapters,
    this.metadata = const ComicMetadata(),
  });

  final String id;
  final String title;
  final int pageCount;
  final DateTime importedAt;
  final List<ImportedChapterInfo> chapters;

  final ComicMetadata metadata;

  ComicSummary get summary => ComicSummary(
    sourceId: 'local',
    id: id,
    title: title,
    subtitle: metadata.authors.isEmpty
        ? metadata.summary?.subtitle
        : metadata.authors.join('、'),
    listSubtitleTagGroups:
        metadata.summary?.listSubtitleTagGroups ??
        (metadata.summary == null && metadata.authors.isNotEmpty
            ? const ['作者']
            : null),
    tags:
        metadata.summary?.tags ??
        [
          for (final author in metadata.authors)
            ComicTag(kind: 'author', name: author, group: '作者'),
          for (final tag in metadata.tags) ComicTag(kind: 'tag', name: tag),
        ],
  );
}
