import 'dart:convert';

/// Stable comic identity, independent of any list or reading entry point.
class ComicIdentity {
  const ComicIdentity(this.source, this.id);
  const ComicIdentity.local(String id) : this('local', id);

  final String source;
  final String id;

  String get key => jsonEncode([source, id]);
}

/// Zero-based page and the fraction of its height above the viewport.
/// Zoom is deliberately not part of persistent reading progress.
class ReadingPosition {
  const ReadingPosition({
    this.pageIndex = 0,
    this.pageOffset = 0,
    this.completed = false,
  });

  final int pageIndex;
  final double pageOffset;
  final bool completed;
}
