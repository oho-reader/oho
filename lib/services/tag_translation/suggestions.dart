/// A dictionary match and the input span it replaces. Queries are formatted by
/// the selected source, not by the dictionary or the search field.
class TagSuggestion {
  const TagSuggestion({
    required this.namespace,
    required this.name,
    required this.translation,
    required this.start,
    required this.end,
    required this.excluded,
  });

  final String namespace;
  final String name;
  final String translation;
  final int start;
  final int end;
  final bool excluded;
}

List<TagSuggestion> suggestTags(
  Map<String, Map<String, String>> names,
  String input,
  int caret, {
  int limit = 200,
}) {
  if (caret < 0 || caret > input.length || limit <= 0) return const [];
  final prefix = input.substring(0, caret);
  if (prefix.isEmpty || RegExp(r'\s$').hasMatch(prefix)) return const [];
  final token = RegExp(r'\S+$').firstMatch(prefix)!;
  var needle = token.group(0)!.toLowerCase();
  final excluded = needle.startsWith('-');
  if (excluded) needle = needle.substring(1);
  String? namespace;
  final colon = needle.indexOf(':');
  if (colon >= 0) {
    namespace = needle.substring(0, colon);
    namespace =
        const {
          'f': 'female',
          'm': 'male',
          'a': 'artist',
          'g': 'group',
          'p': 'parody',
          'c': 'character',
        }[namespace] ??
        namespace;
    needle = needle
        .substring(colon + 1)
        .replaceAll('"', '')
        .replaceAll("'", '');
  }
  needle = needle.replaceAll('_', ' ');
  if (needle.isEmpty) return const [];
  final previous = RegExp(r'\S+\s+$')
      .firstMatch(prefix.substring(0, token.start));
  final pair = previous == null
      ? null
      : '${previous.group(0)!.trim().toLowerCase()} $needle';
  final results = <TagSuggestion>[];
  for (final group in const [
    'female',
    'male',
    'parody',
    'character',
    'other',
    'mixed',
    'language',
    'artist',
    'group',
    'cosplayer',
  ]) {
    if (namespace != null && namespace != group) continue;
    for (final entry in (names[group] ?? const <String, String>{}).entries) {
      final key = entry.key.toLowerCase();
      final paired =
          namespace == null &&
          !excluded &&
          pair != null &&
          key.startsWith(pair);
      if (!paired &&
          !key.startsWith(needle) &&
          !key.split(' ').last.startsWith(needle) &&
          !entry.value.toLowerCase().contains(needle)) {
        continue;
      }
      var end = caret;
      // Complete the current token even when the caret is in its middle.
      while (end < input.length && !RegExp(r'\s').hasMatch(input[end])) {
        end++;
      }
      results.add(
        TagSuggestion(
          namespace: group,
          name: entry.key,
          translation: entry.value,
          start: paired ? previous!.start : token.start,
          end: end,
          excluded: excluded,
        ),
      );
      if (results.length >= limit) return results;
    }
  }
  return results;
}
