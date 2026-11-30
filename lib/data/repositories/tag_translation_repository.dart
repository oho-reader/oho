import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/tags/dictionary.dart';
import 'package:oho/data/services/tags/suggestions.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/search.dart';

/// Application-owned EhTag dictionary state. Never mutates source snapshots.
class TagTranslationRepository extends ChangeNotifier {
  TagTranslationRepository({
    required this.preferences,
    required this.cache,
    required this.downloader,
    DateTime Function()? clock,
    Future<bool> Function()? isWifi,
  }) : _clock = clock ?? DateTime.now,
       _isWifi = isWifi ?? _wifi {
    _unsubscribePreferences = preferences.subscribe(const {
      PrefKeys.tagTranslationEnabled,
    }, reloadPreference);
  }

  late final PreferenceUnsubscribe _unsubscribePreferences;

  static const enabledKey = 'tagTranslation.enabled';
  static const attemptKey = 'tagTranslation.lastAttempt';
  static const wifiProbeKey = 'tagTranslation.lastWifiProbe';
  static const interval = Duration(days: 7);
  static const wifiProbeInterval = Duration(minutes: 15);
  final PreferencesStore preferences;
  final TranslationCache cache;
  final TranslationDownloader downloader;
  final DateTime Function() _clock;
  final Future<bool> Function() _isWifi;
  bool _enabled = true;
  bool _busy = false;
  String? _error;
  TranslationIndex? _index;
  bool get enabled => _enabled;
  bool get busy => _busy;
  String? get error => _error;
  TranslationIndex? get index => _index;
  DateTime? _lastAttempt;
  DateTime? _lastWifiProbe;
  bool _closed = false;
  CancelToken? _cancel;
  Future<void>? _running;
  Future<void> _saved = Future.value();
  Future<void>? _closing;

  static Future<bool> _wifi() async =>
      (await Connectivity().checkConnectivity()).contains(
        ConnectivityResult.wifi,
      );

  Future<void> restore() async {
    try {
      _enabled = await preferences.get(PrefKeys.tagTranslationEnabled) ?? true;
      _lastAttempt = DateTime.tryParse(
        await preferences.get(PrefKeys.tagTranslationLastAttempt) ?? '',
      );
      _lastWifiProbe = DateTime.tryParse(
        await preferences.get(PrefKeys.tagTranslationLastWifiProbe) ?? '',
      );
    } catch (_) {
      _error = '无法读取翻译设置，已使用默认设置';
    }
    try {
      _index = await cache.restore();
    } catch (_) {
      _error = '无法读取翻译缓存，将显示原文';
    }
  }

  List<TagSuggestion> suggestions(String input, int caret) =>
      _index == null ? const [] : suggestTags(_index!.names, input, caret);

  String label(ComicTag tag, {required String? tagSystem}) {
    if (!_enabled || tagSystem != 'ehtag' || tag.translation == null) {
      return tag.name;
    }
    final identity = tag.translation!;
    return _index?.lookup(identity.namespace, identity.name) ?? tag.name;
  }

  String groupLabel(
    String original,
    List<ComicTag> tags, {
    required String? tagSystem,
  }) {
    if (!_enabled ||
        tagSystem != 'ehtag' ||
        tags.isEmpty ||
        tags.any((t) => t.translation == null)) {
      return original;
    }
    final namespaces = tags.map((t) => t.translation!.namespace).toSet();
    if (namespaces.length != 1) return original;
    return _index?.lookup('rows', namespaces.single) ?? original;
  }

  Future<void> reloadPreference() async {
    await _saved;
    if (_closed) return;
    _enabled = await preferences.get(PrefKeys.tagTranslationEnabled) ?? true;
    if (!_enabled) _cancel?.cancel('标签翻译已关闭');
    notifyListeners();
    if (_enabled) unawaited(_enableDownload());
  }

  Future<void> setEnabled(bool value) {
    if (_closed) return Future.value();
    _enabled = value;
    if (!value) _cancel?.cancel('标签翻译已关闭');
    notifyListeners();
    _saved = _saved.then((_) async {
      try {
        await preferences.set(PrefKeys.tagTranslationEnabled, value);
      } catch (_) {
        if (!_closed) {
          _error = '无法保存翻译设置';
          notifyListeners();
        }
      }
    });
    if (value) unawaited(_enableDownload());
    return _saved;
  }

  Future<void> _enableDownload() async {
    await _running;
    if (!_closed && _enabled && _index == null) await update();
  }

  /// First launch may download on any network. Later automatic checks require
  /// Wi-Fi and are throttled even after failure or connectivity plugin errors.
  Future<void> ensureInitialized() => checkForUpdates(firstLaunch: true);
  Future<void> checkForUpdates({bool firstLaunch = false}) {
    if (_closed || !_enabled) return Future.value();
    if (_running != null) return _running!;
    final now = _clock();
    if (_lastAttempt != null && now.difference(_lastAttempt!) < interval) {
      return Future.value();
    }
    final requireWifi = !(firstLaunch && _index == null);
    if (requireWifi &&
        _lastWifiProbe != null &&
        now.difference(_lastWifiProbe!) < wifiProbeInterval) {
      return Future.value();
    }
    return _start(automatic: true, requireWifi: requireWifi);
  }

  Future<void> update() {
    if (_closed || !_enabled) return Future.value();
    return _running ?? _start(automatic: false, requireWifi: false);
  }

  Future<void> _start({required bool automatic, required bool requireWifi}) {
    // Publish the singleflight before notifying listeners, including reentrant calls.
    final completion = Completer<void>();
    _running = completion.future;
    unawaited(
      _run(automatic: automatic, requireWifi: requireWifi).then(
        (_) {
          _running = null;
          completion.complete();
        },
        onError: (Object error, StackTrace stack) {
          _running = null;
          completion.completeError(error, stack);
        },
      ),
    );
    return completion.future;
  }

  Future<void> _run({
    required bool automatic,
    required bool requireWifi,
  }) async {
    final cancel = _cancel = CancelToken();
    final timeout = Timer(
      const Duration(minutes: 3),
      () => cancel.cancel('翻译更新超时'),
    );
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      if (requireWifi) {
        // No Wi-Fi is not a weekly HTTP attempt: allow a later foreground
        // resume to try again, without repeatedly probing a missing plugin.
        _lastWifiProbe = _clock();
        await preferences.set(
          PrefKeys.tagTranslationLastWifiProbe,
          _lastWifiProbe!.toIso8601String(),
        );
        if (!await _isWifi().timeout(const Duration(seconds: 4))) return;
      }
      if (_closed || !_enabled || cancel.isCancelled) return;
      _lastAttempt = _clock();
      // Persist failed HTTP attempts too, including across application restarts.
      await preferences.set(
        PrefKeys.tagTranslationLastAttempt,
        _lastAttempt!.toIso8601String(),
      );
      if (_closed || !_enabled || cancel.isCancelled) return;
      final fresh = await downloader.download(
        cancel,
        currentRelease: _index?.metadata['release'],
      );
      if (_closed || !_enabled || cancel.isCancelled || fresh == null) return;
      await cache.commit(fresh);
      if (!_closed && _enabled && !cancel.isCancelled) _index = fresh;
    } catch (e) {
      if (!_closed && _enabled) {
        _error =
            '${automatic ? '自动检查' : '更新'}失败，继续使用${_index == null ? '原文' : '已有翻译'}：$e';
      }
    } finally {
      timeout.cancel();
      _cancel = null;
      _busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    _unsubscribePreferences();
    _cancel?.cancel('应用关闭');
    downloader.close();
    await _running;
    await _saved;
    super.dispose();
  }
}
