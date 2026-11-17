import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';

/// Decoded pages belong to the reading session, never to viewport widgets.
/// Successful pages survive navigation, mode changes and Flutter cache eviction.
/// Only [dispose] releases them. Failed pages require an explicit [retry].
class ChapterImageCache extends ChangeNotifier {
  ChapterImageCache(
    this.chapter, {
    int ahead = 3,
    PageDecoder? decode,
    this.log,
    this.diagnostic = const {},
  }) : _ahead = _checkAhead(ahead),
       _decode = decode ?? _decodeImage,
       _pages = List.generate(chapter.pageCount, (_) => PageSlot());

  static const _parallelLoads = 2;
  final ChapterContent chapter;
  final AppLog? log;
  final Map<String, Object?> diagnostic;
  final PageDecoder _decode;
  final List<PageSlot> _pages;
  final _queue = ListQueue<int>();
  int _ahead;
  int _active = 0;
  int _completed = 0;
  bool _disposed = false;
  bool _scheduled = false;

  int get ahead => _ahead;
  int get completed => _completed;
  int get pageCount => _pages.length;
  PageSlot operator [](int index) => _pages[index];

  void setAhead(int count, {required int from}) {
    _ahead = _checkAhead(count);
    focus(from);
  }

  /// Load the visible page first, then the configured number of following pages.
  /// Reading order is logical, so this works for both LTR and RTL modes.
  void focus(int index) {
    if (_disposed || pageCount == 0) return;
    load(index);
    for (
      var next = index + 1;
      next <= index + _ahead && next < pageCount;
      next++
    ) {
      _request(next, priority: false);
    }
  }

  Future<void> load(int index) => _request(index, priority: true);

  /// Completes after every page has either a decoded image or a retained error.
  /// The caller keeps the reading surface hidden until this completes.
  Future<void> prepare() => Future.wait([
    for (var index = 0; index < pageCount; index++)
      _request(index, priority: false),
  ]);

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
    Future<void> read() async {
      slot._operation = log?.currentOperation;
      final bytes = await chapter.readPage(index);
      if (_disposed) return;
      final image = await _decode(bytes);
      if (_disposed) {
        image.dispose();
        return;
      }
      slot._image = image;
    }

    try {
      final logger = log;
      if (logger == null) {
        await read();
      } else {
        await logger.run(
          'reading',
          'page_load',
          read,
          policy: LogPolicy.diagnostic,
          sourceId: diagnostic['sourceId'] as String?,
          fields: {
            ...diagnostic,
            'chapterTitle': chapter.title,
            'page': index + 1,
            'retryOf': slot._operation,
          },
          resultFields: (_) => {
            'state': _disposed ? 'superseded' : 'completed',
          },
        );
      }
    } catch (error) {
      if (!_disposed) {
        slot._error = error;
      }
    } finally {
      _active--;
      if (!_disposed) {
        _completed++;
        slot._task!.complete();
        slot._changed();
        notifyListeners();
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
  String? _operation;
  ui.Image? _image;
  Object? _error;
  Completer<void>? _task;

  ui.Image? get image => _image;
  Object? get error => _error;

  void _changed() => notifyListeners();
}

typedef PageDecoder = Future<ui.Image> Function(Uint8List bytes);

Future<ui.Image> _decodeImage(Uint8List bytes) {
  final result = Completer<ui.Image>();
  final stream = comicImageProvider(bytes).resolve(ImageConfiguration.empty);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, synchronous) {
      // Retain our own handle instead of relying on the global LRU image cache.
      final image = info.image.clone();
      info.dispose();
      stream.removeListener(listener);
      result.complete(image);
    },
    onError: (Object error, StackTrace? stack) {
      stream.removeListener(listener);
      result.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return result.future;
}
