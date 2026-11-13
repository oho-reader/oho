import 'dart:convert';

import 'package:oho/domain/source.dart';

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
            if (choice.key is String &&
                (choice.value is String || choice.value is List))
              choice.key as String: choice.value,
        };
      }
    } on FormatException {
      // Invalid local preferences fall back to source defaults.
    }
  }

  final _values = <String, Map<String, Object?>>{};
  String get json => jsonEncode(_values);

  Map<String, Object?> forKey(String key, List<SearchFilter> groups) =>
      Map.unmodifiable({
        for (final group in groups)
          group.key: ?group.choice(_values[key]?[group.key]),
      });

  void apply(
    String key,
    List<SearchFilter> groups,
    Map<String, Object?> choices,
  ) {
    final current = forKey(key, groups);
    _values[key] = {
      for (final group in groups)
        if (!group.enabled && current.containsKey(group.key))
          group.key: current[group.key]!
        else if (group.enabled && group.choice(choices[group.key]) != null)
          group.key: group.choice(choices[group.key]),
    };
  }
}
