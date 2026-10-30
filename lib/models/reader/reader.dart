import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../database/repositories/preferences.dart';

enum ReadingMode {
  leftToRight('从左到右'),
  rightToLeft('从右到左'),
  continuous('连续滚动');

  const ReadingMode(this.label);
  final String label;
}

/// Application-wide reader choices; position and zoom belong to the session.
class ReaderSettings {
  const ReaderSettings({
    this.mode = ReadingMode.leftToRight,
    this.preloadPages = 3,
  }) : assert(preloadPages >= 0 && preloadPages <= maxPreloadPages);

  static const maxPreloadPages = 10;

  final ReadingMode mode;
  final int preloadPages;

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'preloadPages': preloadPages,
  };

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final mode = ReadingMode.values.where((mode) => mode.name == json['mode']);
    final preload = json['preloadPages'];
    return ReaderSettings(
      mode: mode.firstOrNull ?? ReadingMode.leftToRight,
      preloadPages: preload is int && preload >= 0 && preload <= maxPreloadPages
          ? preload
          : 3,
    );
  }
}

/// Owns the loaded settings and serializes writes to its own storage key.
class ReaderSettingsModel extends ChangeNotifier {
  ReaderSettingsModel._(this._store, this._settings, this._errorMessage);

  static const storageKey = 'reader.settings';
  final PreferencesRepository _store;
  ReaderSettings _settings;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ReaderSettings get settings => _settings;
  String? get errorMessage => _errorMessage;

  static Future<ReaderSettingsModel> load([
    PreferencesRepository? store,
  ]) async {
    store ??= PreferencesRepository();
    try {
      final values = await store.getAll(allowList: {storageKey});
      ReaderSettings settings = const ReaderSettings();
      final raw = values[storageKey];
      if (raw is String) {
        try {
          final json = jsonDecode(raw);
          if (json is Map<String, dynamic>) {
            settings = ReaderSettings.fromJson(json);
          }
        } on FormatException {
          // Invalid saved data falls back without changing unrelated settings.
        }
      }
      return ReaderSettingsModel._(store, settings, null);
    } catch (error, stack) {
      debugPrint('读取阅读器设置失败：$error\n$stack');
      return ReaderSettingsModel._(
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
    if (_disposed) throw StateError('ReaderSettingsModel is disposed');
    _settings = next;
    _errorMessage = null;
    notifyListeners();
    // A slower earlier write must never overwrite a newer choice.
    return _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _store.setString(storageKey, jsonEncode(next.toJson()));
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

  Future<void> get saved => _pendingWrite;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Zero-based page and the fraction of its height above the viewport.
/// Zoom is deliberately not part of persistent reading progress.
class ReadingPosition {
  const ReadingPosition({
    this.pageIndex = 0,
    this.pageOffset = 0,
    this.completed = false,
  });

  final int pageIndex;
  final double pageOffset;
  final bool completed;
}

/// Whether a missing saved chapter blocks reading or falls back to the first
/// chapter in an offline-only directory.
enum ReadingResumePolicy { requireSavedChapter, firstAvailableChapter }
