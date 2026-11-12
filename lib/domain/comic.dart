import 'dart:convert';

import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

/// Source-defined tags. The metadata kind is detail-only; groups are labels.
class ComicTag {
  const ComicTag({
    required this.kind,
    required this.name,
    this.group,
    this.searchQuery,
    this.listTarget,
    this.translation,
  });

  ComicTag.fromJson(Map data)
    : kind = data['kind'] as String,
      name = data['name'] as String,
      group = data['group'] as String?,
      searchQuery = data['searchQuery'] as String?,
      listTarget = data['listTarget'] == null
          ? null
          : Map<String, Object?>.unmodifiable(data['listTarget'] as Map),
      translation = data['translation'] == null
          ? null
          : TagTranslationIdentity.fromJson(data['translation'] as Map);

  final String kind;
  final String name;
  final String? group;
  final String? searchQuery;
  final Map<String, Object?>? listTarget;
  final TagTranslationIdentity? translation;

  /// Detail-only display information, never a navigation or classification tag.
  bool get isMetadata => kind == 'metadata';

  Map<String, Object?> toJson() => {
    'kind': kind,
    'name': name,
    if (group != null) 'group': group,
    if (searchQuery != null) 'searchQuery': searchQuery,
    if (listTarget != null) 'listTarget': listTarget,
    if (translation != null) 'translation': translation!.toJson(),
  };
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
    validateComicMetadata({'rating': data});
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

/// Optional source-defined corner label. [tagGroup] suppresses duplicate list tags.
class ComicBadge {
  const ComicBadge({required this.text, this.tagGroup});

  ComicBadge.fromJson(Map data)
    : text = data['text'] as String,
      tagGroup = data['tagGroup'] as String?;

  final String text;
  final String? tagGroup;

  Map<String, Object?> toJson() => {
    'text': text,
    if (tagGroup != null) 'tagGroup': tagGroup,
  };
}

/// List metadata shared by imported comics and source-provided comics.
class ComicSummary {
  const ComicSummary({
    required this.sourceId,
    required this.id,
    required this.title,
    this.coverUrl,
    this.subtitle,
    this.listSubtitleTagGroups,
    this.footer,
    this.badge,
    this.commentCount,
    this.rating,
    this.readingMode = 'chapters',
    this.tags = const [],
  });

  factory ComicSummary.fromJson(String sourceId, Map data) {
    validateComicMetadata(data);
    return ComicSummary(
      sourceId: sourceId,
      id: data['id'] as String,
      title: data['title'] as String,
      coverUrl: data['coverUrl'] as String?,
      subtitle: data['subtitle'] as String?,
      listSubtitleTagGroups: (data['listSubtitleTagGroups'] as List?)
          ?.cast<String>(),
      footer: data['footer'] as String?,
      commentCount: data['commentCount'] as int?,
      badge: data['badge'] == null
          ? null
          : ComicBadge.fromJson(data['badge'] as Map),
      rating: data['rating'] == null
          ? null
          : ComicRating.fromJson(data['rating'] as Map),
      readingMode: data['readingMode'] as String? ?? 'chapters',
      tags: [
        for (final tag in data['tags'] as List? ?? const [])
          ComicTag.fromJson(tag as Map),
      ],
    );
  }

  final String sourceId;
  final String id;
  final String title;
  final String? coverUrl;
  final String? subtitle;

  /// Lists use these groups' translated labels in order instead of [subtitle].
  final List<String>? listSubtitleTagGroups;
  String? listSubtitle({String Function(ComicTag)? label}) {
    final groups = listSubtitleTagGroups;
    if (groups == null) return subtitle;
    final parts = <String>[];
    for (final group in groups) {
      final labels = tags
          .where((tag) => !tag.isMetadata && tag.group == group)
          .map((tag) => label?.call(tag) ?? tag.name);
      if (labels.isNotEmpty) parts.add(labels.join('、'));
    }
    return parts.isEmpty ? null : parts.join(' / ');
  }

  final String? footer;
  final ComicBadge? badge;
  final int? commentCount;
  final ComicRating? rating;
  final String readingMode;
  final List<ComicTag> tags;
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'coverUrl': coverUrl,
    'subtitle': subtitle,
    'listSubtitleTagGroups': listSubtitleTagGroups,
    'footer': footer,
    'commentCount': commentCount,
    'badge': badge?.toJson(),
    'rating': rating?.toJson(),
    'readingMode': readingMode,
    'tags': [for (final tag in tags) tag.toJson()],
  };
  List<String> get authors => [
    for (final tag in tags)
      if (tag.kind == 'author') tag.name,
  ];
  List<String> get tagNames => [
    for (final tag in tags)
      if (tag.kind != 'author' && !tag.isMetadata) tag.name,
  ];
  Map<String, List<ComicTag>> get tagGroups {
    final groups = <String, List<ComicTag>>{};
    for (final tag in tags) {
      (groups[tag.group ?? '标签'] ??= []).add(tag);
    }
    return groups;
  }

  ComicIdentity get identity => ComicIdentity(sourceId, id);
}

/// Detail responses merge omitted fields, while explicit null clears them.
class ComicDetails {
  ComicDetails(
    this.summary, {
    this.description,
    this.status,
    this.related = const [],
    this.offline = false,
    this.sourceError,
  });

  /// App-only state: this metadata is a snapshot, not a fresh source response.
  final bool offline;
  final SourceException? sourceError;

  ComicDetails asOffline(SourceException error) => ComicDetails(
    summary,
    description: description,
    status: status,
    related: related,
    offline: true,
    sourceError: error,
  );

  final ComicSummary summary;
  String? get subtitle => summary.subtitle;
  ComicRating? get rating => summary.rating;
  String get readingMode => summary.readingMode;
  final String? description;
  final String? status;
  final List<ComicSummary> related;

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
      description: data.containsKey('description')
          ? data['description'] as String?
          : previousDetails?.description,
      related: data.containsKey('related')
          ? [
              for (final item in data['related'] as List? ?? [])
                ComicSummary.fromJson(previous.sourceId, item as Map),
            ]
          : previousDetails?.related ?? const [],
      status: data.containsKey('status')
          ? data['status'] as String?
          : previousDetails?.status,
    );
  }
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
