import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'comics.dart';
import 'history.dart';
import 'sources.dart' show SourceException;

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
  final SharedPreferencesAsync _store;
  ReaderSettings _settings;
  String? _errorMessage;
  Future<void> _pendingWrite = Future.value();
  bool _disposed = false;

  ReaderSettings get settings => _settings;
  String? get errorMessage => _errorMessage;

  static Future<ReaderSettingsModel> load([
    SharedPreferencesAsync? store,
  ]) async {
    store ??= SharedPreferencesAsync();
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

/// One chapter's progress-saving protocol, independent of Flutter lifecycles.
/// Callers report displayed positions and flush on suspension, detachment or exit.
class ReadingProgress {
  ReadingProgress({required this._save, this._onError});

  final Future<void> Function(ReadingPosition) _save;
  final void Function(Object error)? _onError;
  bool _failed = false;
  ReadingPosition? _lastPosition;
  ReadingPosition? _pendingPosition;
  Timer? _timer;
  Future<void> _saved = Future.value();

  void report(ReadingPosition position) {
    final previous = _lastPosition;
    if (previous != null &&
        previous.pageIndex == position.pageIndex &&
        (previous.pageOffset - position.pageOffset).abs() < 0.0001 &&
        previous.completed == position.completed) {
      return;
    }
    _lastPosition = position;
    _pendingPosition = position;
    _timer?.cancel();
    if (previous == null) {
      flush();
    } else {
      _timer = Timer(const Duration(milliseconds: 300), flush);
    }
  }

  /// Queues the latest position immediately and waits for all queued writes.
  /// Repeated flushes never save the same pending position twice.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final position = _pendingPosition;
    _pendingPosition = null;
    if (position != null) {
      _saved = _saved.then((_) async {
        try {
          await _save(position);
          _failed = false;
        } catch (error) {
          if (!_failed) {
            _failed = true;
            _onError?.call(error);
          }
        }
      });
    }
    return _saved;
  }
}

/// Whether an unavailable saved chapter blocks reading or falls back to the
/// first chapter in the supplied directory (used for downloaded chapters only).
enum ReadingResumePolicy { requireSavedChapter, firstAvailableChapter }

/// A prepared reading session, independent of routes and Widget lifecycles.
/// Owns chapter selection and history lookup; preparation never saves progress.
class ReadingSession {
  ReadingSession._(this.chapterId, this.chapter, this.position, this.progress);

  final String chapterId;
  final ReadingChapter chapter;
  final ReadingPosition position;
  final ReadingProgress progress;

  static Future<ReadingSession> prepare({
    required ComicIdentity comic,
    ComicSummary? summary,
    required FutureOr<ReadingChapter> Function(String chapterId) loadChapter,
    required ComicDirectory directory,
    String? explicitChapterId,
    ReadingResumePolicy resumePolicy = ReadingResumePolicy.requireSavedChapter,
    History? history,
    void Function(Object error)? onSaveError,
  }) async {
    final previous = explicitChapterId == null
        ? await history?.find(comic)
        : null;
    var candidate = explicitChapterId ?? previous?.chapterId;
    if (explicitChapterId == null &&
        previous != null &&
        resumePolicy == ReadingResumePolicy.firstAvailableChapter) {
      // The supplied directory contains downloaded chapters only. Decide from
      // membership, not load failures: damaged files must never trigger fallback.
      await directory.loadAll();
      if (!directory.items.any((chapter) => chapter.id == candidate)) {
        candidate = null;
      }
    }
    final chapterId = candidate ?? await directory.first();
    final restoring = previous != null && previous.chapterId == chapterId;
    final ReadingChapter chapter;
    try {
      chapter = await loadChapter(chapterId);
    } on SourceException catch (error) {
      if (restoring &&
          resumePolicy == ReadingResumePolicy.requireSavedChapter &&
          error.code == 'notFound') {
        throw const SourceException('notFound', '历史章节已失效，请重新选择章节');
      }
      rethrow;
    }
    final position = restoring ? previous.position : const ReadingPosition();
    return ReadingSession._(
      chapterId,
      chapter,
      position,
      ReadingProgress(
        save: (position) async {
          await history?.save(
            comic: comic,
            chapterId: chapterId,
            title: chapter.title,
            summary: summary,
            pageCount: chapter.pageCount,
            position: position,
          );
        },
        onError: onSaveError,
      ),
    );
  }
}
