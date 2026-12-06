import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';

/// Decoded pages belong to the reading session, never to viewport widgets.
/// Uses a sliding window to bound decoded bitmap memory while keeping nearby pages ready.
class ChapterImageCache extends ChangeNotifier {
  ChapterImageCache(
    this.chapter, {
    int ahead = 3,
    PageDecoder? decode,
    this.log,
    this.diagnostic = const {},
  }) : _ahead = _checkAhead(ahead),
       _decode = decode ?? decodeComicImage,
       _pages = List.generate(chapter.pageCount, (_) => PageSlot());

  static const _parallelLoads = 2;
  static const _maxRawBytesEntries = 4;
  final ChapterContent chapter;
  final AppLog? log;
  final Map<String, Object?> diagnostic;
  final PageDecoder _decode;
  final List<PageSlot> _pages;
  final _queue = ListQueue<int>();
  final _rawBytes = <int, Uint8List>{};
  int _ahead;
  int _active = 0;
  int _completed = 0;
  int _focusIndex = 0;
  bool _preparingAll = false;
  bool _disposed = false;
  bool _scheduled = false;

  int get ahead => _ahead;
  int get completed => _completed;
  int get pageCount => _pages.length;
  PageSlot operator [](int index) => _pages[index];

  Future<Uint8List> readRawPage(int index) async {
    final cached = _rawBytes[index];
    if (cached != null) return cached;
    final bytes = await chapter.readPage(index);
    _rememberRawBytes(index, bytes);
    return bytes;
  }

  void _rememberRawBytes(int index, Uint8List bytes) {
    if (_disposed) return;
    _rawBytes.remove(index);
    _rawBytes[index] = bytes;
    while (_rawBytes.length > _maxRawBytesEntries) {
      _rawBytes.remove(_rawBytes.keys.first);
    }
  }

  void setAhead(int count, {required int from}) {
    _ahead = _checkAhead(count);
    focus(from);
  }

  /// Load the visible page first, then the configured number of following pages.
  /// Reading order is logical, so this works for both LTR and RTL modes.
  void focus(int index) {
    if (_disposed || pageCount == 0) return;
    _focusIndex = index.clamp(0, pageCount - 1);
    if (!_preparingAll) {
      _pruneStaleQueue(_focusIndex);
      _evictDistantPages(_focusIndex);
    }
    load(_focusIndex);
    for (
      var next = _focusIndex + 1;
      next <= _focusIndex + _ahead && next < pageCount;
      next++
    ) {
      _request(next, priority: false);
    }
  }

  void _pruneStaleQueue(int center) {
    if (_queue.isEmpty) return;
    final minKeep = math.max(0, center - 2);
    final maxKeep = math.min(pageCount - 1, center + math.max(_ahead, 2));
    final kept = <int>[];
    for (final queued in _queue) {
      if (queued >= minKeep && queued <= maxKeep) {
        kept.add(queued);
      } else {
        final slot = _pages[queued];
        if (slot._image == null && slot._error == null) {
          final task = slot._task;
          slot._task = null;
          if (task != null && !task.isCompleted) task.complete();
        }
      }
    }
    _queue
      ..clear()
      ..addAll(kept);
  }

  void _evictDistantPages(int center) {
    final behind = 8;
    final forward = math.max(_ahead + 8, 12);
    final maxRetained = behind + forward + 4;
    var retained = 0;
    for (final slot in _pages) {
      if (slot._image != null) retained++;
    }
    if (retained <= maxRetained) return;
    final minKeep = math.max(0, center - behind);
    final maxKeep = math.min(pageCount - 1, center + forward);
    for (var i = 0; i < _pages.length && retained > maxRetained; i++) {
      if (i >= minKeep && i <= maxKeep) continue;
      final slot = _pages[i];
      final image = slot._image;
      if (image == null) continue;
      slot._image = null;
      slot._task = null;
      image.dispose();
      slot._changed();
      retained--;
    }
  }

  Future<void> load(int index) => _request(index, priority: true);

  /// Completes after every page has either a decoded image or a retained error.
  /// The caller keeps the reading surface hidden until this completes.
  Future<void> prepare() {
    _preparingAll = true;
    return Future.wait([
      for (var index = 0; index < pageCount; index++)
        _request(index, priority: false),
    ]);
  }

  Future<void> retry(int index) {
    final slot = _pages[index];
    if (_disposed || slot.error == null) return load(index);
    _completed--;
    slot._task = null;
    slot._error = null;
    slot._changed();
    return load(index);
  }

  Future<void> _request(int index, {required bool priority}) {
    if (_disposed) return Future.value();
    RangeError.checkValidIndex(index, _pages);
    final slot = _pages[index];
    if (slot._task != null) {
      if (priority && _queue.remove(index)) _queue.addFirst(index);
      return slot._task!.future;
    }
    slot._task = Completer<void>();
    if (priority) {
      _queue.addFirst(index);
    } else {
      _queue.addLast(index);
    }
    if (!_scheduled) {
      _scheduled = true;
      scheduleMicrotask(() {
        _scheduled = false;
        _drain();
      });
    }
    return slot._task!.future;
  }

  void _drain() {
    while (!_disposed && _active < _parallelLoads && _queue.isNotEmpty) {
      final index = _queue.removeFirst();
      _active++;
      _load(index);
    }
  }

  Future<void> _load(int index) async {
    final slot = _pages[index];
    try {
      final bytes = await chapter.readPage(index);
      if (_disposed) return;
      _rememberRawBytes(index, bytes);
      final image = await _decode(bytes);
      if (_disposed) {
        image.dispose();
        return;
      }
      slot._image = image;
    } catch (error, stack) {
      if (!_disposed) {
        slot._error = error;
        log?.error(
          'reading',
          'Load page ${index + 1} failed',
          sourceId: diagnostic['sourceId'] as String?,
          fields: {
            'chapter': chapter.title,
            'page': index + 1,
            if (diagnostic['comicId'] != null) 'comicId': diagnostic['comicId'],
            if (diagnostic['chapterId'] != null)
              'chapterId': diagnostic['chapterId'],
          },
          error: error,
          stack: stack,
        );
      }
    } finally {
      _active--;
      if (!_disposed) {
        _completed++;
        final task = slot._task;
        if (task != null && !task.isCompleted) task.complete();
        slot._changed();
        notifyListeners();
        if (!_preparingAll) _evictDistantPages(_focusIndex);
        // Yield between batches so preparing a whole chapter does not starve
        // progress frames.
        Timer.run(_drain);
      }
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _queue.clear();
    _rawBytes.clear();
    for (final slot in _pages) {
      if (slot._task != null && !slot._task!.isCompleted) {
        slot._task!.complete();
      }
      slot.image?.dispose();
      slot.dispose();
    }
    super.dispose();
  }

  static int _checkAhead(int ahead) {
    if (ahead < 0) {
      throw ArgumentError.value(ahead, 'ahead', 'must be nonnegative');
    }
    return ahead;
  }
}

/// Page-local notifications avoid rebuilding the chapter when a neighbor loads.
class PageSlot extends ChangeNotifier {
  ui.Image? _image;
  Object? _error;
  Completer<void>? _task;

  ui.Image? get image => _image;
  Object? get error => _error;

  void _changed() => notifyListeners();
}

typedef PageDecoder = Future<ui.Image> Function(Uint8List bytes);
