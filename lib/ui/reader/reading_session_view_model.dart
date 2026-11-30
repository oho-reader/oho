import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/repositories/reading_session.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';

/// Owns the reading protocol for every chapter visited by one route.
/// Navigation creates this model; the route and reading surface borrow it.
class ReadingSessionViewModel extends ChangeNotifier {
  ReadingSessionViewModel({
    required this.comic,
    required this.directory,
    required this._loadChapter,
    this.history,
    this.log,
    this.summary,
    this.explicitChapterId,
    this.explicitPageIndex,
    this.resumePolicy = ReadingResumePolicy.requireSavedChapter,
    Future<String?> Function(String chapterId, int direction)? adjacentChapter,
    this._onSaveError,
  }) : _adjacentChapter = summary?.readingMode == 'gallery'
           ? null
           : adjacentChapter;

  final AppLog? log;
  final ComicIdentity comic;
  final ChapterDirectory directory;
  final HistoryRepository? history;
  final ComicSummary? summary;
  final String? explicitChapterId;
  final int? explicitPageIndex;
  final ReadingResumePolicy resumePolicy;
  bool get canChooseChapters => summary?.readingMode != 'gallery';
  final void Function(Object error)? _onSaveError;
  final Future<String?> Function(String chapterId, int direction)?
  _adjacentChapter;
  bool get canSwitchAdjacent => _adjacentChapter != null;
  bool? _hasPrevious;
  bool? get hasPrevious => _hasPrevious;
  bool? _hasNext;
  bool? get hasNext => _hasNext;
  String? _previousTitle;
  String? get previousTitle => _previousTitle;
  String? _nextTitle;
  String? get nextTitle => _nextTitle;
  final FutureOr<ChapterContent> Function(String chapterId) _loadChapter;
  final Set<ReadingSession> _sessions = {};
  ReadingSession? _session;
  ReadingSession? get session => _session;
  bool _switching = false;
  bool get switching => _switching;
  bool _loading = false;
  Object? _error;
  Object? get error => _error;
  Future<void>? _closing;
  bool _closed = false;

  Future<ReadingSession> _prepare(String? chapterId, {int? pageIndex}) =>
      ReadingSession.prepare(
        comic: comic,
        summary: summary,
        loadChapter: _loadChapter,
        directory: directory,
        history: history,
        explicitChapterId: chapterId,
        explicitPageIndex: pageIndex,
        resumePolicy: resumePolicy,
        onSaveError: _onSaveError,
      );

  Future<void> loadInitial() async {
    if (_closing != null || _loading || _session != null) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _replace(await _prepare(explicitChapterId, pageIndex: explicitPageIndex));
    } catch (error, stack) {
      log?.error(
        'reader',
        'Load reading chapter failed',
        error: error,
        stack: stack,
        sourceId: comic.source,
      );
      if (_closing == null) _error = error;
    } finally {
      _loading = false;
      if (_closing == null) notifyListeners();
    }
  }

  Future<void> switchTo(String chapterId) => _switch(() async => chapterId);

  Future<void> switchAdjacent(int direction) => _switch(
    () async => _adjacentChapter?.call(_session!.chapterId, direction),
  );

  Future<void> _switch(Future<String?> Function() resolve) async {
    if (_closing != null || _switching || _session == null) return;
    _switching = true;
    notifyListeners();
    try {
      final chapterId = await resolve();
      if (_closing != null || chapterId == null) return;
      await _session!.progress.flush();
      if (_closing != null) return;
      _replace(await _prepare(chapterId));
    } catch (error, stack) {
      log?.error(
        'reader',
        'Switch chapter failed',
        error: error,
        stack: stack,
        sourceId: comic.source,
      );
      if (_closing == null) rethrow;
    } finally {
      _switching = false;
      if (_closing == null) notifyListeners();
    }
  }

  void _replace(ReadingSession next) {
    if (_closing != null || _closed) return;
    _sessions.add(next);
    _session = next;
    _hasPrevious = _hasNext = null;
    _previousTitle = _nextTitle = null;
    notifyListeners();
    unawaited(_loadAdjacent(next));
  }

  Future<void> _loadAdjacent(ReadingSession chapter) async {
    final adjacent = _adjacentChapter;
    if (adjacent == null) return;
    try {
      final ids = await Future.wait([
        adjacent(chapter.chapterId, -1),
        adjacent(chapter.chapterId, 1),
      ]);
      if (_closing != null || _session != chapter) return;
      _hasPrevious = ids[0] != null;
      _hasNext = ids[1] != null;
      _previousTitle = directory.items
          .where((item) => item.id == ids[0])
          .firstOrNull
          ?.title;
      _nextTitle = directory.items
          .where((item) => item.id == ids[1])
          .firstOrNull
          ?.title;
      notifyListeners();
    } catch (error, stack) {
      log?.error(
        'reader',
        'Find adjacent chapters failed',
        error: error,
        stack: stack,
        sourceId: comic.source,
      );
    }
  }

  /// Positions stay bound to their chapter, including during widget removal.
  void reportPosition(ReadingSession chapter, ReadingPosition position) {
    if (!_closed && _sessions.contains(chapter)) {
      chapter.progress.report(position);
    }
  }

  Future<void> flush() async {
    for (final chapter in _sessions.toList()) {
      try {
        await chapter.progress.flush();
      } catch (error, stack) {
        log?.error(
          'reader',
          'Save reading progress failed',
          error: error,
          stack: stack,
          sourceId: comic.source,
        );
        rethrow;
      }
    }
  }

  /// Stops chapter activation immediately. Outgoing surfaces may still report
  /// until removal completes; only then is every chapter's final write drained.
  Future<void> close({Future<void>? afterRemoval}) =>
      _closing ??= _close(afterRemoval);

  Future<void> _close(Future<void>? afterRemoval) async {
    await afterRemoval;
    await flush();
    _closed = true;
    super.dispose();
  }
}
