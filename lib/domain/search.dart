import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source_display.dart';

enum SearchFilterScope {
  both('标题和标签'),
  title('标题'),
  tags('标签（含作者）');

  const SearchFilterScope(this.label);
  final String label;
}

enum SearchFilterMatch {
  contains('包含'),
  exact('完全相同');

  const SearchFilterMatch(this.label);
  final String label;
}

class SearchFilterRule {
  SearchFilterRule({
    required String keyword,
    this.scope = SearchFilterScope.both,
    this.match = SearchFilterMatch.contains,
  }) : keyword = keyword.trim() {
    if (this.keyword.isEmpty) throw ArgumentError.value(keyword, 'keyword');
  }

  final String keyword;
  final SearchFilterScope scope;
  final SearchFilterMatch match;

  bool matches(ComicSummary comic, {SourceDisplay? display}) {
    final needle = keyword.toLowerCase();
    bool matchesText(String text) => switch (match) {
      SearchFilterMatch.contains => text.toLowerCase().contains(needle),
      SearchFilterMatch.exact => text.toLowerCase() == needle,
    };
    final contentIds = display == null
        ? const <String>{}
        : {
            ...display.list.tags,
            for (final field in display.fields.entries)
              if (field.value.role == 'author') field.key,
          };
    final contentText = [
      for (final id in contentIds)
        if (comic.fields[id]?.state == 'value')
          for (final item in comic.fields[id]!.items)
            if (item.text != null) item.text!,
    ];
    return (scope != SearchFilterScope.tags && matchesText(comic.title)) ||
        (scope != SearchFilterScope.title && contentText.any(matchesText));
  }

  Map<String, Object?> toJson() => {
    'keyword': keyword,
    'scope': scope.name,
    'match': match.name,
  };

  static SearchFilterRule? fromJson(Object? value) {
    if (value is! Map || value['keyword'] is! String) return null;
    final keyword = (value['keyword'] as String).trim();
    final scope = SearchFilterScope.values
        .where((scope) => scope.name == value['scope'])
        .firstOrNull;
    final match = SearchFilterMatch.values
        .where((match) => match.name == value['match'])
        .firstOrNull;
    if (keyword.isEmpty || scope == null || match == null) return null;
    return SearchFilterRule(keyword: keyword, scope: scope, match: match);
  }
}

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
