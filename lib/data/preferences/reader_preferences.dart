import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/reader.dart';

/// Owns the loaded settings and serializes writes to its own storage key.
class ReaderPreferences extends ChangeNotifier {
  ReaderPreferences._(
    this._store,
    this._settings,
    this._errorMessage,
    this.log,
  );

  static const storageKey = 'reader.settings';
  final PreferencesStore _store;
  final AppLog? log;
  ReaderSettings _settings;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ReaderSettings get settings => _settings;
  String? get errorMessage => _errorMessage;

  static Future<ReaderPreferences> load({
    PreferencesStore? store,
    AppLog? log,
  }) async {
    store ??= PreferencesStore();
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
      return ReaderPreferences._(store, settings, null, log);
    } catch (error, stack) {
      log?.record(
        LogLevel.warning,
        'preferences',
        'load_failed',
        fields: {'kind': 'reader'},
        error: error,
        stack: stack,
      );
      return ReaderPreferences._(
        store,
        const ReaderSettings(),
        '读取阅读器设置失败，已使用默认设置',
        log,
      );
    }
  }

  Future<void> reload() async {
    await saved;
    final loaded = await ReaderPreferences.load(store: _store, log: log);
    if (!_disposed) {
      _settings = loaded._settings;
      _errorMessage = loaded._errorMessage;
      notifyListeners();
    }
    loaded.dispose();
  }

  Future<void> setMode(ReadingMode mode) =>
      _update(_settings.copyWith(mode: mode));

  Future<void> setPreloadPages(int count) {
    if (count < 0 || count > ReaderSettings.maxPreloadPages) {
      throw ArgumentError.value(count, 'count', '不支持的预加载页数');
    }
    return _update(_settings.copyWith(preloadPages: count));
  }

  Future<void> setTapToTurn(bool enabled) =>
      _update(_settings.copyWith(tapToTurn: enabled));

  Future<void> setDoubleTapZoom(bool enabled) =>
      _update(_settings.copyWith(doubleTapZoom: enabled));

  Future<void> setLongPressZoom(bool enabled) =>
      _update(_settings.copyWith(longPressZoom: enabled));

  Future<void> _update(ReaderSettings next) {
    if (_disposed) throw StateError('ReaderPreferences is disposed');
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
        log?.record(
          LogLevel.error,
          'preferences',
          'save_failed',
          fields: {'kind': 'reader'},
          error: error,
          stack: stack,
        );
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
