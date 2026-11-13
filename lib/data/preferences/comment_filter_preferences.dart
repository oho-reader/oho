import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';

/// Device-wide keywords used only for comment body presentation.
class CommentFilterPreferences extends ChangeNotifier {
  CommentFilterPreferences({PreferencesStore? store})
    : _store = store ?? PreferencesStore();

  static const storageKey = 'comments.keywords';
  final PreferencesStore _store;
  final List<String> _keywords = [];
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;
  String? _errorMessage;

  List<String> get keywords => List.unmodifiable(_keywords);
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  bool hides(String content) {
    final text = content.toLowerCase();
    return _keywords.any((keyword) => text.contains(keyword.toLowerCase()));
  }

  static Future<CommentFilterPreferences> load([
    PreferencesStore? store,
  ]) async {
    final model = CommentFilterPreferences(store: store);
    for (final keyword
        in await model._store.getStringList(storageKey) ?? <String>[]) {
      model._add(keyword);
    }
    return model;
  }

  bool _add(String value) {
    final keyword = value.trim();
    if (keyword.isEmpty ||
        _keywords.any((item) => item.toLowerCase() == keyword.toLowerCase())) {
      return false;
    }
    _keywords.add(keyword);
    return true;
  }

  Future<void> add(String keyword) => _add(keyword) ? _save() : saved;

  Future<void> reorder(int oldIndex, int newIndex) {
    _keywords.insert(newIndex, _keywords.removeAt(oldIndex));
    return _save();
  }

  Future<void> remove(int index) {
    _keywords.removeAt(index);
    return _save();
  }

  Future<void> _save() {
    final keywords = List.of(_keywords);
    _errorMessage = null;
    notifyListeners();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setStringList(storageKey, keywords);
        if (!_disposed && _errorMessage != null) {
          _errorMessage = null;
          notifyListeners();
        }
      } catch (_) {
        if (!_disposed) {
          _errorMessage = '未能保存评论过滤设置，重启后可能丢失';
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
