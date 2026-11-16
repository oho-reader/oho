import 'dart:convert';

import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';
import 'package:oho/domain/source_display.dart';

/// Translation DTO for the host-managed tag dictionary.
class ComicTag {
  const ComicTag({
    required this.kind,
    required this.name,
    this.group,
    this.translation,
  });

  final String kind;
  final String name;
  final String? group;
  final TagTranslationIdentity? translation;
}

class TagTranslationIdentity {
  const TagTranslationIdentity({required this.namespace, required this.name});
  TagTranslationIdentity.fromJson(Map data)
    : namespace = data['namespace'] as String,
      name = data['name'] as String;
  final String namespace;
  final String name;
  Map<String, Object?> toJson() => {'namespace': namespace, 'name': name};
}

class ComicRating {
  const ComicRating({required this.value, required this.max, this.count});
  factory ComicRating.fromJson(Map data) {
    validateComicRating(data);
    return ComicRating(
      value: data['value'] as num,
      max: data['max'] as num,
      count: data['count'] as int?,
    );
  }
  final num value;
  final num max;
  final int? count;
  Map<String, Object?> toJson() => {
    'value': value,
    'max': max,
    if (count != null) 'count': count,
  };
}

/// List metadata shared by imported comics and source-provided comics.
class ComicSummary {
  const ComicSummary({
    required this.sourceId,
    required this.id,
    required this.title,
    this.coverUrl,
    this.commentCount,
    this.readingMode = 'chapters',
    this.fields = const {},
    this.observed = true,
  });

  factory ComicSummary.fromJson(String sourceId, Map data) {
    validateComicMetadata(data);
    return ComicSummary(
      sourceId: sourceId,
      id: data['id'] as String,
      title: data['title'] as String,
      fields: Map.unmodifiable({
        for (final entry in sourceObject(
          data.containsKey('fields')
              ? data['fields']
              : const <String, Object?>{},
          'fields',
        ).entries)
          entry.key: ComicField.fromJson(sourceObject(entry.value, 'field')),
      }),
      observed: data['observed'] as bool? ?? true,
      coverUrl: data['coverUrl'] as String?,
      commentCount: data['commentCount'] as int?,
      readingMode: data['readingMode'] as String? ?? 'chapters',
    );
  }

  final String sourceId;
  final String id;
  final String title;
  final String? coverUrl;
  final int? commentCount;
  final String readingMode;
  final Map<String, ComicField> fields;
  final bool observed;
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'fields': {
      for (final entry in fields.entries) entry.key: entry.value.toJson(),
    },
    'observed': observed,
    'coverUrl': coverUrl,
    'commentCount': commentCount,
    'readingMode': readingMode,
  };

  ComicIdentity get identity => ComicIdentity(sourceId, id);
}

/// Detail responses merge omitted fields, while explicit null clears them.
class ComicDetails {
  ComicDetails(
    this.summary, {
    this.detailSubtitle,
    this.description,
    this.status,
    this.likesCount,
    this.isLiked = false,
    this.canUnlike = true,
    this.chapters = const [],
  });

  final ComicSummary summary;
  String get readingMode => summary.readingMode;
  final String? detailSubtitle;
  final String? description;
  final String? status;
  // Account state belongs to fresh details, never persisted list summaries.
  final int? likesCount;
  final bool isLiked;
  final bool canUnlike;
  // Complete transient directory, never persisted in list/canonical metadata.
  final List<ChapterInfo> chapters;

  ComicDetails withLike(ComicLike like) => ComicDetails(
    summary,
    detailSubtitle: detailSubtitle,
    description: description,
    status: status,
    chapters: chapters,
    likesCount: like.likesCount,
    isLiked: like.isLiked,
    canUnlike: canUnlike,
  );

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
        ...(previousDetails?.summary ?? previous).toJson(),
        ...data,
      }),
      detailSubtitle: data.containsKey('detailSubtitle')
          ? data['detailSubtitle'] as String?
          : previousDetails?.detailSubtitle,
      likesCount: data['likesCount'] as int?,
      isLiked: data['isLiked'] as bool? ?? false,
      canUnlike: data['canUnlike'] as bool? ?? true,
      description: data.containsKey('description')
          ? data['description'] as String?
          : previousDetails?.description,
      chapters: List.unmodifiable([
        for (final item in data['chapters'] as List? ?? [])
          ChapterInfo.fromJson(item as Map),
      ]),
      status: data.containsKey('status')
          ? data['status'] as String?
          : previousDetails?.status,
    );
  }
}

/// Confirmed result of a source-owned like operation.
class ComicLike {
  const ComicLike({required this.isLiked, this.likesCount});
  final bool isLiked;
  final int? likesCount;
}

/// Stable comic identity, independent of any list or reading entry point.
class ComicIdentity {
  const ComicIdentity(this.source, this.id);
  const ComicIdentity.local(String id) : this('local', id);

  final String source;
  final String id;

  String get key => jsonEncode([source, id]);
}

/// Plain text only; the host never renders source HTML or submits comments.
class ComicComment {
  ComicComment(Map data)
    : id = data['id'] as String,
      author = data['author'] as String,
      content = data['content'] as String,
      avatarUrl = data['avatarUrl'] as String?,
      timeText = data['timeText'] as String?,
      replyCount = data['replyCount'] as int? ?? 0,
      createdAt = data['createdAt'] == null
          ? null
          : DateTime.parse(data['createdAt'] as String);
  final String id;
  final String author;
  final String content;
  final String? avatarUrl;
  final String? timeText;
  final int replyCount;
  final DateTime? createdAt;
}

class ComicCommentPage {
  ComicCommentPage(Map data, {this.canReadReplies = false})
    : items = [
        for (final item in data['items'] as List) ComicComment(item as Map),
      ],
      totalPages = data['totalPages'] as int;
  final List<ComicComment> items;
  final int totalPages;
  final bool canReadReplies;
}

class ComicThumbnailTarget {
  ComicThumbnailTarget(Map data)
    : id = data['id'] as String,
      pageIndex = data['pageIndex'] as int,
      chapterId = data['chapterId'] as String?,
      image = Map<String, Object?>.from(data['image'] as Map);
  final String id;
  final int pageIndex;
  final String? chapterId;
  final Map<String, Object?> image;
}

typedef ComicInputSuggestion = ({String sourceName, ComicSummary comic});
