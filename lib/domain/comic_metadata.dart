import 'package:oho/domain/comic.dart';

/// Portable, inert metadata. Source identities never install or execute a source.
class ComicMetadata {
  const ComicMetadata({
    this.title,
    this.description,
    this.authors = const [],
    this.tags = const [],
    this.series,
    this.number,
    this.volume,
    this.originalSource,
    this.originalComicId,
    this.stableId,
    this.summary,
  });

  final String? title;
  final String? description;
  final List<String> authors;
  final List<String> tags;
  final String? series;
  final String? number;
  final String? volume;
  final String? originalSource;
  final String? originalComicId;
  final String? stableId;
  final ComicSummary? summary;

  Map<String, Object?> toJson() => {
    'title': title,
    'description': description,
    'authors': authors,
    'tags': tags,
    'series': series,
    'number': number,
    'volume': volume,
    'originalSource': originalSource,
    'originalComicId': originalComicId,
    'stableId': stableId,
    if (summary != null) 'summary': summary!.toJson(),
  };

  factory ComicMetadata.fromJson(Map data) => ComicMetadata(
    title: data['title'] as String?,
    description: data['description'] as String?,
    authors: (data['authors'] as List? ?? []).cast<String>(),
    tags: (data['tags'] as List? ?? []).cast<String>(),
    series: data['series'] as String?,
    number: data['number'] as String?,
    volume: data['volume'] as String?,
    originalSource: data['originalSource'] as String?,
    originalComicId: data['originalComicId'] as String?,
    stableId: data['stableId'] as String?,
    summary: data['summary'] == null
        ? null
        : ComicSummary.fromJson(
            data['originalSource'] as String? ?? 'local',
            data['summary'] as Map,
          ),
  );
}
