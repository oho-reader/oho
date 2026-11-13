import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/search.dart';
import 'package:oho/domain/source_display.dart';

/// Application-wide search presentation preferences, independent of sources.
class SearchFilterPreferences extends ChangeNotifier {
  SearchFilterPreferences({PreferencesStore? store})
    : _store = store ?? PreferencesStore();

  static const storageKey = 'search.settings';
  final PreferencesStore _store;
  final List<SearchFilterRule> _rules = [];
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _errorMessage;

  List<SearchFilterRule> get rules => List.unmodifiable(_rules);
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  bool hides(ComicSummary comic, {SourceDisplay? display}) =>
      _rules.any((rule) => rule.matches(comic, display: display));

  static Future<SearchFilterPreferences> load([PreferencesStore? store]) async {
    final model = SearchFilterPreferences(store: store);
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

  Future<void> reorder(int oldIndex, int newIndex) {
    _rules.insert(newIndex, _rules.removeAt(oldIndex));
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
