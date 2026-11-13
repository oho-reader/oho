import 'package:oho/domain/comic.dart';
import 'package:oho/domain/comic_metadata.dart';
import 'package:oho/domain/source_display.dart';

/// Imported metadata is inert and cannot navigate an installed source.
final importedComicDisplay = SourceDisplay.fromJson({
  'fields': {
    'authors': {
      'label': '作者',
      'type': 'text',
      'action': 'none',
      'role': 'author',
    },
    'tags': {'label': '标签', 'type': 'text', 'action': 'none'},
  },
  'list': {
    'subtitle': ['authors'],
    'tags': ['tags'],
  },
  'detail': ['authors', 'tags'],
  'capabilities': {},
});

ComicField _localField(List<String> values) {
  final items = [
    for (final value in values)
      if (value.trim().isNotEmpty) ComicDisplayItem(text: value),
  ];
  return items.isEmpty
      ? const ComicField(state: 'empty')
      : ComicField(state: 'value', items: items);
}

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
    fields: {
      'authors': _localField(metadata.authors),
      'tags': _localField(metadata.tags),
    },
  );
}
