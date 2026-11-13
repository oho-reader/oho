import 'dart:typed_data';

/// A gallery is exposed as one readable chapter throughout the host.
const galleryChapterId = '__gallery__';

class ChapterInfo {
  const ChapterInfo({
    required this.id,
    required this.title,
    required this.order,
    this.group,
    this.groupId,
  });
  ChapterInfo.fromJson(Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      order = data['order'] as num,
      group = (data['group'] as Map?)?['title'] as String?,
      groupId = (data['group'] as Map?)?['id'] as String?;
  final String id;
  final String title;
  final num order;
  final String? group;
  final String? groupId;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'order': order,
    if (groupId != null) 'group': {'id': groupId!, 'title': group!},
  };
}

/// One chapter in logical reading order, independent of its storage or source.
///
/// [pageCount] must be positive and stable for this instance. [readPage] accepts
/// a zero-based index and returns encoded image bytes. Calls may be concurrent,
/// may fail asynchronously, and may be repeated to retry a failed page. The
/// implementation owns any source authentication, transport and temporary cache.
abstract interface class ChapterContent {
  String get title;
  int get pageCount;
  Future<Uint8List> readPage(int index);
}
