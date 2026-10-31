/// Case-insensitive natural order, with a deterministic tie-breaker.
int naturalCompare(String a, String b) {
  final chunks = RegExp(r'\d+|\D+');
  final left = chunks.allMatches(a.toLowerCase()).toList();
  final right = chunks.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i][0]!;
    final y = right[i][0]!;
    final nx = BigInt.tryParse(x);
    final ny = BigInt.tryParse(y);
    final result = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
    if (result != 0) return result;
  }
  final lengthOrder = left.length.compareTo(right.length);
  return lengthOrder != 0 ? lengthOrder : a.compareTo(b);
}
