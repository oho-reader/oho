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
