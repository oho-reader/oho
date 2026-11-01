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
