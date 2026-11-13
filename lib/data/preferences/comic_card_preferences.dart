import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';

class ComicCardPreferences extends ChangeNotifier {
  ComicCardPreferences({PreferencesStore? store, this.log})
    : _store = store ?? PreferencesStore();

  static const storageKey = 'comic_cards.settings';
  final PreferencesStore _store;
  final AppLog? log;
  bool _showFavoriteBadge = true;
  bool _showProgressBadge = true;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  bool get showFavoriteBadge => _showFavoriteBadge;
  bool get showProgressBadge => _showProgressBadge;
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  static Future<ComicCardPreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) async {
    final model = ComicCardPreferences(store: store, log: log);
    try {
      final raw = await model._store.getString(storageKey);
      if (raw != null) {
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) {
          if (json['showFavoriteBadge'] case final bool value) {
            model._showFavoriteBadge = value;
          }
          if (json['showProgressBadge'] case final bool value) {
            model._showProgressBadge = value;
          }
        }
      }
    } on FormatException {
      // Invalid saved data uses defaults.
    } catch (error, stack) {
      log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'kind': 'comic_cards'},
        error: error,
        stack: stack,
      );
      model._errorMessage = '读取漫画卡片设置失败，已使用默认设置';
    }
    return model;
  }

  Future<void> reload() async {
    await saved;
    final loaded = await ComicCardPreferences.load(store: _store, log: log);
    if (!_disposed) {
      _showFavoriteBadge = loaded._showFavoriteBadge;
      _showProgressBadge = loaded._showProgressBadge;
      _errorMessage = loaded._errorMessage;
      notifyListeners();
    }
    loaded.dispose();
  }

  Future<void> setShowFavoriteBadge(bool value) {
    if (_disposed) throw StateError('ComicCardPreferences is disposed');
    _showFavoriteBadge = value;
    return _save();
  }

  Future<void> setShowProgressBadge(bool value) {
    if (_disposed) throw StateError('ComicCardPreferences is disposed');
    _showProgressBadge = value;
    return _save();
  }

  Future<void> _save() {
    final raw = jsonEncode({
      'showFavoriteBadge': _showFavoriteBadge,
      'showProgressBadge': _showProgressBadge,
    });
    _errorMessage = null;
    notifyListeners();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, raw);
      } catch (error, stack) {
        log?.record(
          LogLevel.error,
          'preferences',
          'save_failed',
          fields: {'kind': 'comic_cards'},
          error: error,
          stack: stack,
        );
        if (!_disposed) {
          _errorMessage = '未能保存漫画卡片设置，重启后可能丢失';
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
