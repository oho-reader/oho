import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/reading.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/image_cache.dart';

/// Owns one chapter cache. The viewport only borrows decoded images.
class ReaderViewModel extends ChangeNotifier {
  factory ReaderViewModel({
    required ChapterContent chapter,
    required ReadingPosition initialPosition,
    ReadingProgress? progress,
    required bool preloadAll,
    required int ahead,
    AppLog? log,
  }) => ReaderViewModel._(
    chapter,
    initialPosition,
    progress,
    preloadAll,
    ahead,
    log,
  );
  ReaderViewModel._(
    this._chapter,
    ReadingPosition initialPosition,
    this.progress,
    this._preloadAll,
    int ahead,
    this.log,
  ) {
    _restore(initialPosition);
    progress?.report(
      ReadingPosition(
        pageIndex: index,
        pageOffset: pageOffset,
        completed: initialPosition.completed,
      ),
    );
    _startCache(ahead);
  }
  final AppLog? log;
  ChapterContent _chapter;
  ReadingProgress? progress;
  bool _preloadAll;
  late ChapterImageCache cache;
  Future<void>? ready;
  int index = 0;
  double pageOffset = 0;
  bool controlsVisible = true;
  bool preparing = false;
  bool _disposed = false;
  int _generation = 0;

  void _restore(ReadingPosition position) {
    index = _chapter.pageCount <= 0
        ? 0
        : position.pageIndex.clamp(0, _chapter.pageCount - 1);
    pageOffset = position.pageOffset.isFinite
        ? position.pageOffset.clamp(0.0, 1.0)
        : 0;
  }

  void _startCache(int ahead) {
    cache = ChapterImageCache(_chapter, ahead: ahead, log: log);
    if (_preloadAll) {
      _prepare();
    } else {
      ready = null;
      preparing = false;
      cache.focus(index);
    }
  }

  void _prepare() {
    final generation = ++_generation;
    preparing = true;
    ready = cache.prepare().whenComplete(() {
      if (_disposed || generation != _generation) return;
      preparing = false;
      notifyListeners();
    });
  }

  void update({
    required ChapterContent chapter,
    required ReadingPosition initialPosition,
    required ReadingProgress? progress,
    required bool preloadAll,
    required int ahead,
  }) {
    if (_chapter != chapter || this.progress != progress) unawaited(flush());
    this.progress = progress;
    final previousPreload = _preloadAll;
    _preloadAll = preloadAll;
    if (_chapter != chapter) {
      ++_generation;
      cache.dispose();
      _chapter = chapter;
      _restore(initialPosition);
      controlsVisible = true;
      _startCache(ahead);
    } else if (preloadAll && !previousPreload) {
      _prepare();
    } else if (!preloadAll && previousPreload) {
      ++_generation;
      preparing = false;
      cache.setAhead(ahead, from: index);
    }
  }

  void seek(int value) {
    index = value;
    pageOffset = 0;
    if (!_preloadAll) cache.focus(value);
    notifyListeners();
  }

  void reportPosition(ReadingPosition position) {
    pageOffset = position.pageOffset;
    progress?.report(position);
  }

  void toggleControls() {
    controlsVisible = !controlsVisible;
    notifyListeners();
  }

  void setAhead(int ahead) {
    if (!_preloadAll) cache.setAhead(ahead, from: index);
  }

  Future<void> flush() async {
    await progress?.flush();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    unawaited(flush());
    cache.dispose();
    super.dispose();
  }
}
