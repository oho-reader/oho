import 'dart:convert';

import 'sources.dart';

/// Persisted choices are scoped by the caller (explore column or category source).
/// Removed keys/options never leak into requests after a source update.
class SourceFilterSelections {
  SourceFilterSelections(String? raw) {
    if (raw == null) return;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return;
      for (final entry in data.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        _values[entry.key as String] = {
          for (final choice in (entry.value as Map).entries)
            if (choice.key is String && choice.value is String)
              choice.key as String: choice.value as String,
        };
      }
    } on FormatException {
      // Invalid local preferences fall back to source defaults.
    }
  }

  final _values = <String, Map<String, String>>{};
  String get json => jsonEncode(_values);

  Map<String, String> forKey(String key, List<SearchFilter> groups) =>
      Map.unmodifiable({
        for (final group in groups)
          if (group.options.containsKey(_values[key]?[group.key]))
            group.key: _values[key]![group.key]!
          else if (group.defaultValue != null)
            group.key: group.defaultValue!,
      });

  void apply(
    String key,
    List<SearchFilter> groups,
    Map<String, String> choices,
  ) {
    final current = forKey(key, groups);
    _values[key] = {
      for (final group in groups)
        if (!group.enabled && current.containsKey(group.key))
          group.key: current[group.key]!
        else if (group.enabled && group.options.containsKey(choices[group.key]))
          group.key: choices[group.key]!,
    };
  }
}
