import 'package:oho/domain/search.dart';

final _trailingSpacePattern = RegExp(r'\s$');
final _tokenPattern = RegExp(r'\S+$');
final _previousTokenPattern = RegExp(r'\S+\s+$');
final _whitespacePattern = RegExp(r'\s');

List<TagSuggestion> suggestTags(
  Map<String, Map<String, String>> names,
  String input,
  int caret, {
  int limit = 200,
}) {
  if (caret < 0 || caret > input.length || limit <= 0) return const [];
  final prefix = input.substring(0, caret);
  if (prefix.isEmpty || _trailingSpacePattern.hasMatch(prefix)) return const [];
  final token = _tokenPattern.firstMatch(prefix)!;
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
  final previous = _previousTokenPattern.firstMatch(
    prefix.substring(0, token.start),
  );
  final pair = previous == null
      ? null
      : '${previous.group(0)!.trim().toLowerCase()} $needle';
  var end = caret;
  // Complete the current token even when the caret is in its middle.
  while (end < input.length && !_whitespacePattern.hasMatch(input[end])) {
    end++;
  }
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
      if (!paired && !key.startsWith(needle)) {
        final lastSpace = key.lastIndexOf(' ');
        final lastWordMatches =
            lastSpace >= 0 && key.startsWith(needle, lastSpace + 1);
        if (!lastWordMatches && !entry.value.toLowerCase().contains(needle)) {
          continue;
        }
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
