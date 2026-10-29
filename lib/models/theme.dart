import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ThemeAppearance { light, dark, system }

enum ThemePalette {
  dynamicColors('系统动态', null),
  pink('淡粉色', 0xFFF4B8C8),
  red('红色', 0xFFF44336),
  orange('橙色', 0xFFFF9800),
  amber('琥珀色', 0xFFFFC107),
  yellow('黄色', 0xFFFFEB3B),
  lime('酸橙色', 0xFFCDDC39),
  lightGreen('浅绿色', 0xFF8BC34A),
  green('绿色', 0xFF4CAF50),
  teal('青色', 0xFF009688),
  cyan('蓝绿色', 0xFF00BCD4),
  lightBlue('浅蓝色', 0xFF03A9F4),
  blue('蓝色', 0xFF2196F3),
  indigo('靛蓝色', 0xFF3F51B5),
  purple('紫色', 0xFF9C27B0),
  deepPurple('深紫色', 0xFF673AB7),
  blueGrey('蓝灰色', 0xFF607D8B),
  brown('棕色', 0xFF795548),
  grey('灰色', 0xFF9E9E9E);

  const ThemePalette(this.label, this.seed);
  final String label;
  final int? seed;
}

class ThemeSettingsModel extends ChangeNotifier {
  ThemeSettingsModel({SharedPreferencesAsync? store})
    : _store = store ?? SharedPreferencesAsync();

  static const storageKey = 'theme.settings';
  final SharedPreferencesAsync _store;
  ThemeAppearance _mode = ThemeAppearance.system;
  ThemePalette _palette = ThemePalette.pink;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ThemeAppearance get mode => _mode;
  ThemePalette get palette => _palette;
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

  Future<void> setPalette(ThemePalette palette) {
    if (_disposed) throw StateError('ThemeSettingsModel is disposed');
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
