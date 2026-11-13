import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/settings.dart';

class ThemePreferences extends ChangeNotifier {
  ThemePreferences({PreferencesStore? store, this.log})
    : _store = store ?? PreferencesStore();

  static const storageKey = 'theme.settings';
  final PreferencesStore _store;
  final AppLog? log;
  ThemeAppearance _mode = ThemeAppearance.system;
  ThemePalette _palette = ThemePalette.pink;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ThemeAppearance get mode => _mode;
  ThemePalette get palette => _palette;
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  static Future<ThemePreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) async {
    final model = ThemePreferences(store: store, log: log);
    try {
      final values = await model._store.getAll(allowList: {storageKey});
      final raw = values[storageKey];
      if (raw is String) {
        try {
          final json = jsonDecode(raw);
          if (json is Map<String, dynamic>) {
            model._mode =
                ThemeAppearance.values
                    .where((m) => m.name == json['mode'])
                    .firstOrNull ??
                ThemeAppearance.system;
            model._palette =
                ThemePalette.values
                    .where((palette) => palette.name == json['palette'])
                    .firstOrNull ??
                ThemePalette.pink;
          }
        } on FormatException {
          // Invalid saved data uses the defaults.
        }
      }
    } catch (error, stack) {
      log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'kind': 'theme'},
        error: error,
        stack: stack,
      );
      model._errorMessage = '读取主题设置失败，已使用默认设置';
    }
    return model;
  }

  Future<void> reload() async {
    await saved;
    final loaded = await ThemePreferences.load(store: _store, log: log);
    if (!_disposed) {
      _mode = loaded._mode;
      _palette = loaded._palette;
      _errorMessage = loaded._errorMessage;
      notifyListeners();
    }
    loaded.dispose();
  }

  Future<void> setMode(ThemeAppearance mode) {
    if (_disposed) throw StateError('ThemePreferences is disposed');
    _mode = mode;
    return _save();
  }

  Future<void> setPalette(ThemePalette palette) {
    if (_disposed) throw StateError('ThemePreferences is disposed');
    _palette = palette;
    return _save();
  }

  Future<void> _save() {
    final raw = jsonEncode({'mode': _mode.name, 'palette': _palette.name});
    _errorMessage = null;
    notifyListeners();
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, raw);
        if (!_disposed) {
          _errorMessage = null;
          notifyListeners();
        }
      } catch (error, stack) {
        log?.record(
          LogLevel.error,
          'preferences',
          'save_failed',
          fields: {'kind': 'theme'},
          error: error,
          stack: stack,
        );
        if (!_disposed) {
          _errorMessage = '未能保存主题设置，重启后可能丢失';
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
