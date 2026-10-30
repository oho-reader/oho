import 'dart:convert';
import 'dart:typed_data';

import '../sources/api.dart';

/// List metadata shared by imported comics and source-provided comics.
class ComicSummary {
  const ComicSummary({
    required this.sourceId,
    required this.id,
    required this.title,
    this.coverUrl,
    this.authors = const [],
    this.tags = const [],
  });

  ComicSummary.fromJson(this.sourceId, Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      coverUrl = data['coverUrl'] as String?,
      authors = [
        for (final tag in data['tags'] as List? ?? const [])
          if ((tag as Map)['kind'] == 'author') tag['name'] as String,
      ],
      tags = [
        for (final tag in data['tags'] as List? ?? const [])
          if ((tag as Map)['kind'] != 'author') tag['name'] as String,
      ];

  final String sourceId;
  final String id;
  final String title;
  final String? coverUrl;
  final List<String> authors;
  final List<String> tags;
  ComicIdentity get identity => ComicIdentity(sourceId, id);
}

/// Detail responses merge omitted fields, while explicit null clears them.
class ComicDetails {
  ComicDetails(this.summary, {this.description, this.status});
  final ComicSummary summary;
  final String? description;
  final String? status;

  factory ComicDetails.merge(
    ComicSummary previous,
    Map data, {
    ComicDetails? previousDetails,
  }) {
    if (data['id'] != previous.id) {
      throw const SourceException('invalidData', '漫画详情 ID 不匹配');
    }
    return ComicDetails(
      ComicSummary.fromJson(previous.sourceId, {
        'id': previous.id,
        'title': previous.title,
        'coverUrl': previous.coverUrl,
        'tags': [
          for (final author in previous.authors)
            {'kind': 'author', 'name': author},
          for (final tag in previous.tags) {'kind': 'genre', 'name': tag},
        ],
        ...data,
      }),
      description: data.containsKey('description')
          ? data['description'] as String?
          : previousDetails?.description,
      status: data.containsKey('status')
          ? data['status'] as String?
          : previousDetails?.status,
    );
  }
}

class ComicChapter {
  const ComicChapter({
    required this.id,
    required this.title,
    required this.order,
    this.group,
  });
  ComicChapter.fromJson(Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      order = data['order'] as num,
      group = (data['group'] as Map?)?['title'] as String?;
  final String id;
  final String title;
  final num order;
  final String? group;
}

/// Stable comic identity, independent of any list or reading entry point.
class ComicIdentity {
  const ComicIdentity(this.source, this.id);
  const ComicIdentity.local(String id) : this('local', id);

  final String source;
  final String id;

  String get key => jsonEncode([source, id]);
}

/// One chapter in logical reading order, independent of its storage or source.
///
/// [pageCount] must be positive and stable for this instance. [readPage] accepts
/// a zero-based index and returns encoded image bytes. Calls may be concurrent,
/// may fail asynchronously, and may be repeated to retry a failed page. The
/// implementation owns any source authentication, transport and temporary cache.
abstract interface class ReadingChapter {
  String get title;
  int get pageCount;
  Future<Uint8List> readPage(int index);
}

class LocalComic {
  const LocalComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
  });

  final String id;
  final String title;
  final int pageCount;
  final DateTime importedAt;

  ComicSummary get summary =>
      ComicSummary(sourceId: 'local', id: id, title: title);
}
