import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';

/// Route-owned pagination and bounded sprite/finished-image caches. No body fallback.
class ComicThumbnails extends ChangeNotifier {
  ComicThumbnails({
    required this.gallery,
    required this.fetch,
    required this.read,
  });
  final bool gallery;
  final Future<Map> Function(String? cursor) fetch;
  final Future<Uint8List> Function(Map<String, Object?> request) read;
  final items = <ComicThumbnailTarget>[];
  final _cursors = <String>{};
  String? _cursor;
  bool complete = false;
  bool loading = false;
  Object? error;
  bool _disposed = false;
  final _cache = <String, Uint8List>{};
  final _pending = <String, Future<Uint8List>>{};
  final _slots = List.generate(3, (_) => Future<void>.value());
  int _nextSlot = 0;
  int _cacheBytes = 0;
  final _images = <String, Uint8List>{};
  final _imagePending = <String, Future<Uint8List>>{};
  int _imageBytes = 0;
  static const _maxImages = 128;
  static const _maxImageBytes = 16 * 1024 * 1024;

  Future<void> loadNext() async {
    if (_disposed || loading || complete) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final data = await fetch(_cursor);
      validateSourceResult('getThumbnails', data);
      final batch = [
        for (final raw in data['items'] as List)
          ComicThumbnailTarget(raw as Map),
      ];
      final ids = items.map((item) => item.id).toSet();
      final next = data['nextCursor'] as String?;
      for (final item in batch) {
        if (!ids.add(item.id) ||
            (!gallery && item.chapterId == null) ||
            (gallery && item.chapterId != null)) {
          throw const SourceException('invalidData', '缩略图 ID 重复或阅读目标不明确');
        }
      }
      if (next != null && (_cursors.contains(next) || next == _cursor)) {
        throw const SourceException('invalidData', '缩略图 cursor 循环');
      }
      if (_disposed) return;
      items.addAll(batch);
      if (next != null) _cursors.add(next);
      _cursor = next;
      complete = next == null;
    } catch (failure) {
      if (!_disposed) error = failure;
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<Uint8List> _sprite(Map<String, Object?> image) {
    if (_disposed) return Future.error(StateError('Thumbnails disposed'));
    final request = Map<String, Object?>.of(image)..remove('crop');
    final key = jsonEncode(request);
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return Future.value(cached);
    }
    return _pending[key] ??= (() {
      final slot = _nextSlot++ % _slots.length;
      final future = _slots[slot]
          .then((_) async {
            if (_disposed) throw StateError('Thumbnails disposed');
            final bytes = await read(request);
            if (!_disposed && bytes.length <= 16 * 1024 * 1024) {
              _cache[key] = bytes;
              _cacheBytes += bytes.length;
              while (_cache.length > 12 || _cacheBytes > 16 * 1024 * 1024) {
                _cacheBytes -= _cache.remove(_cache.keys.first)!.length;
              }
            }
            return bytes;
          })
          .whenComplete(() {
            _pending.remove(key);
          });
      _slots[slot] = future.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
      return future;
    })();
  }

  void invalidate(ComicThumbnailTarget item) {
    final request = Map<String, Object?>.of(item.image)..remove('crop');
    final removed = _cache.remove(jsonEncode(request));
    if (removed != null) _cacheBytes -= removed.length;
    final image = _images.remove(jsonEncode(item.image));
    if (image != null) _imageBytes -= image.length;
  }

  final _decodeSlots = List.generate(2, (_) => Future<void>.value());
  int _nextDecodeSlot = 0;

  Future<Uint8List> bytes(ComicThumbnailTarget item) {
    if (_disposed) return Future.error(StateError('Thumbnails disposed'));
    final key = jsonEncode(item.image);
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
      // Preserve both the bytes' identity (MemoryImage cache key) and first frame.
      return SynchronousFuture(cached);
    }
    return _imagePending[key] ??= _loadImage(item, key).whenComplete(() {
      _imagePending.remove(key);
    });
  }

  Future<Uint8List> _loadImage(ComicThumbnailTarget item, String key) async {
    var bytes = await _sprite(item.image);
    final crop = item.image['crop'] as Map?;
    if (crop != null) {
      final slot = _nextDecodeSlot++ % _decodeSlots.length;
      final result = _decodeSlots[slot].then((_) {
        if (_disposed) throw StateError('Thumbnails disposed');
        return _crop(bytes, crop);
      });
      _decodeSlots[slot] = result.then<void>(
        (_) {},
        onError: (Object _, StackTrace _) {},
      );
      bytes = await result;
    }
    if (!_disposed && bytes.length <= _maxImageBytes) {
      _images[key] = bytes;
      _imageBytes += bytes.length;
      while (_images.length > _maxImages || _imageBytes > _maxImageBytes) {
        _imageBytes -= _images.remove(_images.keys.first)!.length;
      }
    }
    return bytes;
  }

  final _decodedSprites = <Uint8List, ui.Image>{};
  static const _maxDecodedSprites = 4;

  Future<ui.Image> _decodedSprite(Uint8List bytes) async {
    final cached = _decodedSprites.remove(bytes);
    if (cached != null) {
      _decodedSprites[bytes] = cached;
      return cached;
    }
    final decoded = await decodeComicImage(bytes);
    if (_disposed) {
      decoded.dispose();
      throw StateError('Thumbnails disposed');
    }
    _decodedSprites[bytes] = decoded;
    while (_decodedSprites.length > _maxDecodedSprites) {
      _decodedSprites.remove(_decodedSprites.keys.first)?.dispose();
    }
    return decoded;
  }

  Future<Uint8List> _crop(Uint8List bytes, Map crop) async {
    ui.Image? result;
    ui.Picture? picture;
    try {
      final image = await _decodedSprite(bytes);
      final rect = ui.Rect.fromLTWH(
        (crop['x'] as num).toDouble(),
        (crop['y'] as num).toDouble(),
        (crop['width'] as num).toDouble(),
        (crop['height'] as num).toDouble(),
      );
      if (rect.right > image.width || rect.bottom > image.height) {
        throw const SourceException('invalidData', '缩略图裁切超出图像范围');
      }
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        image,
        rect,
        ui.Rect.fromLTWH(0, 0, rect.width, rect.height),
        ui.Paint(),
      );
      picture = recorder.endRecording();
      result = await picture.toImage(rect.width.ceil(), rect.height.ceil());
      final encoded = await result.toByteData(format: ui.ImageByteFormat.png);
      return encoded!.buffer.asUint8List();
    } finally {
      result?.dispose();
      picture?.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final image in _decodedSprites.values) {
      image.dispose();
    }
    _decodedSprites.clear();
    _cache.clear();
    _pending.clear();
    _cacheBytes = 0;
    _images.clear();
    _imagePending.clear();
    _imageBytes = 0;
    super.dispose();
  }
}
