/// Adds newly available entries to the saved order and sorts entries in place.
/// Unavailable keys stay in the order so returning sources regain their position.
bool syncSourceOrder<T>(
  List<T> entries,
  List<String> order, {
  required String Function(T) keyOf,
}) {
  var added = false;
  for (final entry in entries) {
    final key = keyOf(entry);
    if (!order.contains(key)) {
      order.add(key);
      added = true;
    }
  }
  entries.sort(
    (a, b) => order.indexOf(keyOf(a)).compareTo(order.indexOf(keyOf(b))),
  );
  return added;
}

/// Moves an available entry without moving the saved slots of unavailable keys.
List<T> reorderSources<T>(
  List<T> entries,
  List<String> order,
  int oldIndex,
  int newIndex, {
  required String Function(T) keyOf,
}) {
  final reordered = [...entries];
  reordered.insert(newIndex, reordered.removeAt(oldIndex));
  final keys = entries.map(keyOf).toSet();
  var index = 0;
  for (var i = 0; i < order.length; i++) {
    if (keys.contains(order[i])) order[i] = keyOf(reordered[index++]);
  }
  return reordered;
}
