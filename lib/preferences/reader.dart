import 'package:flutter/foundation.dart';

import '../io/preferences/reader.dart';
import 'reader_settings.dart';

/// One loaded, application-owned source of truth for both settings entrances.
class ReaderPreferences extends ChangeNotifier {
  ReaderPreferences._(this._store, this._settings, this._errorMessage);

  final ReaderSettingsStorage _store;
  ReaderSettings _settings;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ReaderSettings get settings => _settings;
  String? get errorMessage => _errorMessage;

  static Future<ReaderPreferences> load(ReaderSettingsStorage store) async {
    try {
      return ReaderPreferences._(store, await store.read(), null);
    } catch (error, stack) {
      debugPrint('读取阅读器设置失败：$error\n$stack');
      return ReaderPreferences._(
        store,
        const ReaderSettings(),
        '读取阅读器设置失败，已使用默认设置',
      );
    }
  }

  Future<void> setMode(ReadingMode mode) =>
      _update(ReaderSettings(mode: mode, preloadPages: _settings.preloadPages));

  Future<void> setPreloadPages(int count) {
    if (count < 0 || count > ReaderSettings.maxPreloadPages) {
      throw ArgumentError.value(count, 'count', '不支持的预加载页数');
    }
    return _update(ReaderSettings(mode: _settings.mode, preloadPages: count));
  }

  Future<void> _update(ReaderSettings next) {
    if (_disposed) throw StateError('ReaderPreferences is disposed');
    _settings = next;
    _errorMessage = null;
    notifyListeners();
    // Serialize full snapshots so a slower earlier write cannot win.
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.write(next);
        if (!_disposed && identical(_settings, next)) {
          _errorMessage = null;
          notifyListeners();
        }
      } catch (error, stack) {
        debugPrint('保存阅读器设置失败：$error\n$stack');
        if (!_disposed) {
          _errorMessage = '未能保存阅读器设置，重启后可能丢失';
          notifyListeners();
        }
      }
    });
  }

  /// Lets application shutdown (and tests) drain already requested writes.
  Future<void> get saved => _pendingWrite;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
