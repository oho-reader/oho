/// Edges are viewport fractions, not image-center positions.
int selectReadingPage(
  Iterable<({int index, double leading, double trailing})> positions,
  int pageCount,
) {
  final visible = positions
      .where((p) => p.trailing > .001 && p.leading < 1)
      .toList();
  if (visible.isEmpty) return 0;
  if (visible.any((p) => p.index == 0 && p.leading >= -.001)) return 0;
  if (visible.any((p) => p.index == pageCount - 1 && p.trailing <= 1.001)) {
    return pageCount - 1;
  }
  double distance(({int index, double leading, double trailing}) p) =>
      .5 < p.leading
      ? p.leading - .5
      : .5 > p.trailing
      ? .5 - p.trailing
      : 0;
  return visible.reduce((a, b) => distance(a) <= distance(b) ? a : b).index;
}
