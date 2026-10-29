import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeAppearance { light, dark, system }

enum ThemeColor {
  pink('淡粉色', 0xFFF4B8C8),
  purple('紫色', 0xFFB39DDB),
  blue('蓝色', 0xFF90CAF9),
  green('绿色', 0xFFA5D6A7),
  orange('橙色', 0xFFFFCC80);

  const ThemeColor(this.label, this.seed);
  final String label;
  final int seed;
}

class ThemeSettingsModel extends ChangeNotifier {
  ThemeSettingsModel({SharedPreferencesAsync? store})
    : _store = store ?? SharedPreferencesAsync();

  static const storageKey = 'theme.settings';
  final SharedPreferencesAsync _store;
  ThemeAppearance _mode = ThemeAppearance.system;
  ThemeColor _color = ThemeColor.pink;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ThemeAppearance get mode => _mode;
  ThemeColor get color => _color;
  String? get errorMessage => _errorMessage;
  Future<void> get saved => _pendingWrite;

  static Future<ThemeSettingsModel> load([
    SharedPreferencesAsync? store,
  ]) async {
    final model = ThemeSettingsModel(store: store);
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
            model._color =
                ThemeColor.values
                    .where((c) => c.name == json['color'])
                    .firstOrNull ??
                ThemeColor.pink;
          }
        } on FormatException {
          // Invalid saved data uses the defaults.
        }
      }
    } catch (error, stack) {
      debugPrint('读取主题设置失败：$error\n$stack');
      model._errorMessage = '读取主题设置失败，已使用默认设置';
    }
    return model;
  }

  Future<void> setMode(ThemeAppearance mode) {
    if (_disposed) throw StateError('ThemeSettingsModel is disposed');
    _mode = mode;
    return _save();
  }

  Future<void> setColor(ThemeColor color) {
    if (_disposed) throw StateError('ThemeSettingsModel is disposed');
    _color = color;
    return _save();
  }

  Future<void> _save() {
    final raw = jsonEncode({'mode': _mode.name, 'color': _color.name});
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
        debugPrint('保存主题设置失败：$error\n$stack');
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
