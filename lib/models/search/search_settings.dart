import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../database/repositories/preferences.dart';
import '../comics/comics.dart';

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

  bool matches(ComicSummary comic) {
    final needle = keyword.toLowerCase();
    bool matchesText(String text) => switch (match) {
      SearchFilterMatch.contains => text.toLowerCase().contains(needle),
      SearchFilterMatch.exact => text.toLowerCase() == needle,
    };
    return (scope != SearchFilterScope.tags && matchesText(comic.title)) ||
        (scope != SearchFilterScope.title &&
            comic.tags.any((tag) => !tag.isMetadata && matchesText(tag.name)));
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

/// Application-wide search presentation preferences, independent of sources.
class SearchSettingsModel extends ChangeNotifier {
  SearchSettingsModel({PreferencesRepository? store})
    : _store = store ?? PreferencesRepository();

  static const storageKey = 'search.settings';
  final PreferencesRepository _store;
  final List<SearchFilterRule> _rules = [];
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _errorMessage;

  List<SearchFilterRule> get rules => List.unmodifiable(_rules);
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  bool hides(ComicSummary comic) => _rules.any((rule) => rule.matches(comic));

  static Future<SearchSettingsModel> load([
    PreferencesRepository? store,
  ]) async {
    final model = SearchSettingsModel(store: store);
    final raw = await model._store.getString(storageKey);
    if (raw != null) {
      try {
        final data = jsonDecode(raw);
        if (data is Map && data['rules'] is List) {
          for (final value in data['rules'] as List) {
            final rule = SearchFilterRule.fromJson(value);
            if (rule != null) model._rules.add(rule);
          }
        }
      } on FormatException {
        // Malformed preferences must not prevent searching.
      }
    }
    return model;
  }

  Future<void> add(SearchFilterRule rule) {
    _rules.add(rule);
    return _save();
  }

  Future<void> update(int index, SearchFilterRule rule) {
    _rules[index] = rule;
    return _save();
  }

  Future<void> remove(int index) {
    _rules.removeAt(index);
    return _save();
  }

  Future<void> _save() {
    final raw = jsonEncode({
      'rules': [for (final rule in _rules) rule.toJson()],
    });
    _errorMessage = null;
    notifyListeners();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, raw);
        if (!_disposed && _errorMessage != null) {
          _errorMessage = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          _errorMessage = '未能保存搜索设置，重启后可能丢失';
          notifyListeners();
        }
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
