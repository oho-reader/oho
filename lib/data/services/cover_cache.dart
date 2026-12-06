import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/comic.dart';
import 'package:path/path.dart' as p;

class _CoverEntry {
  _CoverEntry({
    required this.url,
    required this.used,
    required this.size,
    this.generation = 0,
  });

  final String url;
  int used;
  final int size;
  final int generation;

  Map<String, Object?> toJson() => {'url': url, 'used': used, 'size': size};

  static _CoverEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url'];
    final used = raw['used'];
    final size = raw['size'];
    if (url is! String || used is! int || size is! int || size <= 0) {
      return null;
    }
    return _CoverEntry(url: url, used: used, size: size);
  }
}

/// Dedicated disk cache for remote comic covers.
///
/// Decoded in-memory caching lives exclusively in Flutter's [ImageCache] via
/// [CachedComicImage]. This service manages disk persistence, per-key
/// concurrent file access, retention-priority LRU eviction, and manual refresh
/// epochs without retaining raw bytes in RAM when [directory] is provided.
class CoverCache extends ChangeNotifier {
  CoverCache({
    this.directory,
    this.log,
    this.maxBytes = 200 * 1024 * 1024,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Directory? directory;
  final AppLog? log;
  final int maxBytes;
  final DateTime Function() _now;

  final _entries = <String, _CoverEntry>{};
  final _retained = <String>{};
  final _epochs = <String, int>{};
  final _inflight = <(String, String, int), Future<Uint8List>>{};
  final _keyLocks = <String, Future<void>>{};
  // Used only when directory == null (headless unit tests).
  final _ephemeral = <String, Uint8List>{};

  int _generation = 0;
  int _totalBytes = 0;
  Future<void>? _indexIo;
  Future<void>? _pruneIo;
  Timer? _saveTimer;
  DateTime? _lastIoWarning;
  bool _pruneScheduled = false;
  bool _closed = false;
  bool _notificationPending = false;

  String _name(String key) => sha256.convert(utf8.encode(key)).toString();
  File _file(String name) => File(p.join(directory!.path, name));
  int get _time => _now().millisecondsSinceEpoch;

  void _ioWarning(String event, Object error, StackTrace stack) {
    final now = _now();
    if (_lastIoWarning != null &&
        now.difference(_lastIoWarning!) < const Duration(minutes: 1)) {
      return;
    }
    _lastIoWarning = now;
    log?.warning(
      'cover_cache',
      'Cover cache $event',
      error: error,
      stack: stack,
    );
  }

  Future<T> _withKeyLock<T>(String key, Future<T> Function() action) {
    final previous = _keyLocks[key] ?? Future<void>.value();
    final completer = Completer<void>();
    _keyLocks[key] = completer.future;
    return previous.then((_) => action()).whenComplete(() {
      if (identical(_keyLocks[key], completer.future)) {
        _keyLocks.remove(key);
      }
      completer.complete();
    });
  }

  Future<T> _indexExclusive<T>(Future<T> Function() action) {
    final previous = _indexIo;
    final result = previous == null ? action() : previous.then((_) => action());
    late final Future<void> tracked;
    tracked = result
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            _ioWarning('index_io_failed', error, stack);
          },
        )
        .whenComplete(() {
          if (identical(_indexIo, tracked)) _indexIo = null;
        });
    _indexIo = tracked;
    return result;
  }

  Future<void> initialize() async {
    if (directory == null) return;
    try {
      await directory!.create(recursive: true);
      final raw = jsonDecode(await _file('index.json').readAsString());
      if (raw is! Map || raw['version'] != 1 || raw['entries'] is! Map) {
        throw const FormatException('Invalid cover cache index');
      }
      for (final entry in (raw['entries'] as Map).entries) {
        if (entry.key is! String) continue;
        final parsed = _CoverEntry.fromJson(entry.value);
        if (parsed != null) {
          _entries[entry.key as String] = parsed;
        }
      }
      _recomputeTotalBytes();
    } catch (_) {
      _entries.clear();
      _totalBytes = 0;
    }

    final validNames = _entries.keys.map(_name).toSet();
    try {
      await for (final entity in directory!.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (entity is File &&
            name != 'index.json' &&
            !validNames.contains(name)) {
          try {
            await entity.delete();
          } on FileSystemException catch (_) {}
        }
      }
    } on FileSystemException catch (_) {}

    if (_totalBytes > maxBytes) {
      await _enqueuePrune();
    }
  }

  void _recomputeTotalBytes() {
    _totalBytes = _entries.values.fold<int>(0, (sum, e) => sum + e.size);
  }

  /// Updates the set of library-retained comic keys used as eviction priority.
  void retain(Set<String> keys) {
    if (_closed || setEquals(keys, _retained)) return;
    _retained
      ..clear()
      ..addAll(keys);
  }

  /// Total bytes currently stored in the remote cover cache.
  int get totalBytes => _totalBytes;

  int epoch(ComicIdentity identity) =>
      _generation + (_epochs[identity.key] ?? 0);

  /// Reads a cached cover from disk without triggering network fetches.
  Future<Uint8List?> peekDisk(ComicSummary comic) async {
    final url = comic.coverUrl;
    if (url == null || url.isEmpty) return null;
    final key = comic.identity.key;
    final current = _entries[key];
    if (current == null || current.url != url) return null;
    return _withKeyLock(key, () => _readExisting(key, url));
  }

  Future<Uint8List> getOrFetch(
    ComicSummary comic,
    Future<Uint8List> Function() fetch,
  ) {
    final url = comic.coverUrl;
    if (url == null || url.isEmpty) {
      throw ArgumentError.value(
        comic.coverUrl,
        'comic.coverUrl',
        'Cover URL must not be empty',
      );
    }
    final key = comic.identity.key;
    final startGeneration = _generation;
    final startEpoch = epoch(comic.identity);
    final requestKey = (key, url, startEpoch);
    return _inflight.putIfAbsent(requestKey, () async {
      try {
        final cached = await _withKeyLock(
          key,
          () => _readExisting(key, url, logHit: true, comic: comic),
        );
        if (cached != null) return cached;

        final bytes = await fetch();
        if (_closed ||
            epoch(comic.identity) != startEpoch ||
            bytes.isEmpty ||
            bytes.length > maxBytes) {
          return bytes;
        }
        await _withKeyLock(key, () async {
          if (_closed || epoch(comic.identity) != startEpoch) return;
          final written = await _writeEntry(
            key,
            url,
            bytes,
            generation: startGeneration,
          );
          if (!written) return;
          if (_totalBytes > maxBytes) _schedulePrune();
          _scheduleSave();
        });
        return bytes;
      } finally {
        _inflight.remove(requestKey);
      }
    });
  }

  /// Replaces or clears the cover for [comic] and advances its epoch so older
  /// in-flight fetches cannot overwrite the new state.
  Future<void> replace(ComicSummary comic, Uint8List? bytes) async {
    final key = comic.identity.key;
    final writeGeneration = _generation;
    _epochs[key] = (_epochs[key] ?? 0) + 1;
    await _withKeyLock(key, () async {
      _removeEntryMetadata(key);
      _ephemeral.remove(key);
      if (bytes == null || bytes.isEmpty || bytes.length > maxBytes) {
        await _deleteDiskFile(key);
      } else {
        await _writeEntry(
          key,
          comic.coverUrl ?? '',
          bytes,
          generation: writeGeneration,
        );
      }
    });
    if (_totalBytes > maxBytes) _schedulePrune();
    _scheduleSave();
    _notify();
  }

  /// Clears all cached remote covers and advances the global epoch so callers
  /// bypass in-memory caches and re-fetch covers on demand.
  Future<void> clear() async {
    if (_closed) return;
    final clearGeneration = ++_generation;
    _saveTimer?.cancel();
    _saveTimer = null;

    await _pruneIo;
    final keys = <String>{
      ..._entries.keys,
      ..._ephemeral.keys,
      ..._keyLocks.keys,
    };
    for (final key in keys) {
      if (_closed) return;
      await _withKeyLock(key, () async {
        final entry = _entries[key];
        if (entry != null && entry.generation >= clearGeneration) return;
        _removeEntryMetadata(key);
        _ephemeral.remove(key);
        await _deleteDiskFile(key);
      });
    }

    if (directory != null && !_closed) {
      final validNames = _entries.keys.map(_name).toSet();
      try {
        if (await directory!.exists()) {
          await for (final entity in directory!.list(followLinks: false)) {
            final name = p.basename(entity.path);
            if (entity is File &&
                name != 'index.json' &&
                name != 'index.tmp' &&
                !name.endsWith('.tmp') &&
                !validNames.contains(name)) {
              try {
                await entity.delete();
              } on FileSystemException catch (_) {}
            }
          }
        }
      } on FileSystemException catch (error, stack) {
        _ioWarning('cover_clear_failed', error, stack);
      }
    }

    if (!_closed) {
      await _indexExclusive(_save);
      _notify();
    }
  }

  Future<Uint8List?> _readExisting(
    String key,
    String expectedUrl, {
    bool logHit = false,
    ComicSummary? comic,
  }) async {
    final entry = _entries[key];
    if (entry == null || entry.url != expectedUrl) return null;
    try {
      final bytes = directory == null
          ? _ephemeral[key]
          : await _file(_name(key)).readAsBytes();
      if (bytes == null || bytes.isEmpty) {
        _removeEntryMetadata(key);
        _ephemeral.remove(key);
        await _deleteDiskFile(key);
        _scheduleSave();
        return null;
      }
      final now = _time;
      if (now - entry.used >= const Duration(minutes: 5).inMilliseconds) {
        entry.used = now;
        _scheduleSave();
      }
      return bytes;
    } on FileSystemException {
      _removeEntryMetadata(key);
      _scheduleSave();
      return null;
    }
  }

  bool _dirCreated = false;

  Future<bool> _writeEntry(
    String key,
    String url,
    Uint8List bytes, {
    required int generation,
  }) async {
    if (directory != null) {
      try {
        if (!_dirCreated) {
          await directory!.create(recursive: true);
          _dirCreated = true;
        }
        final name = _name(key);
        final temporary = _file('$name.tmp');
        await temporary.writeAsBytes(bytes);
        await temporary.rename(_file(name).path);
      } on FileSystemException catch (error, stack) {
        _dirCreated = false;
        _ioWarning('cover_save_failed', error, stack);
        return false;
      }
    } else {
      _ephemeral[key] = bytes;
    }
    _removeEntryMetadata(key);
    _entries[key] = _CoverEntry(
      url: url,
      used: _time,
      size: bytes.length,
      generation: generation,
    );
    _totalBytes += bytes.length;
    return true;
  }

  void _removeEntryMetadata(String key) {
    final existing = _entries.remove(key);
    if (existing != null) {
      _totalBytes = (_totalBytes - existing.size).clamp(0, 1 << 62);
    }
  }

  Future<void> _deleteDiskFile(String key) async {
    if (directory == null) return;
    try {
      final file = _file(_name(key));
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (_) {}
  }

  void _schedulePrune() {
    if (_closed || _pruneScheduled) return;
    _pruneScheduled = true;
    scheduleMicrotask(() {
      _pruneScheduled = false;
      if (!_closed && _totalBytes > maxBytes) {
        unawaited(_enqueuePrune());
      }
    });
  }

  Future<void> _enqueuePrune() {
    final previous = _pruneIo;
    final work = previous == null ? _prune() : previous.then((_) => _prune());
    late final Future<void> tracked;
    tracked = work
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            _ioWarning('prune_failed', error, stack);
          },
        )
        .whenComplete(() {
          if (identical(_pruneIo, tracked)) _pruneIo = null;
        });
    _pruneIo = tracked;
    return work;
  }

  Future<void> _prune() async {
    var evictedAny = false;
    while (_totalBytes > maxBytes && _entries.isNotEmpty && !_closed) {
      final nonRetained = <String>[];
      final retained = <String>[];
      for (final key in _entries.keys) {
        if (_retained.contains(key)) {
          retained.add(key);
        } else {
          nonRetained.add(key);
        }
      }
      int byUsed(String a, String b) =>
          _entries[a]!.used.compareTo(_entries[b]!.used);
      nonRetained.sort(byUsed);
      retained.sort(byUsed);
      final candidates = [...nonRetained, ...retained];
      var progress = false;
      for (final key in candidates) {
        if (_totalBytes <= maxBytes || _closed) break;
        await _withKeyLock(key, () async {
          if (_totalBytes <= maxBytes) return;
          final entry = _entries[key];
          if (entry == null) return;
          _removeEntryMetadata(key);
          _ephemeral.remove(key);
          await _deleteDiskFile(key);
          evictedAny = true;
          progress = true;
        });
      }
      if (!progress) break;
    }
    if (evictedAny) _scheduleSave();
  }

  void _notify() {
    if (_notificationPending || _closed) return;
    _notificationPending = true;
    scheduleMicrotask(() {
      _notificationPending = false;
      if (!_closed) notifyListeners();
    });
  }

  void _scheduleSave() {
    if (directory == null || _closed || _saveTimer != null) return;
    _saveTimer = Timer(const Duration(seconds: 2), () {
      _saveTimer = null;
      unawaited(_indexExclusive(_save));
    });
  }

  Future<void> _save() async {
    if (directory == null) return;
    try {
      await directory!.create(recursive: true);
      final file = _file('index.tmp');
      await file.writeAsString(
        jsonEncode({
          'version': 1,
          'entries': {
            for (final entry in _entries.entries)
              entry.key: entry.value.toJson(),
          },
        }),
        flush: true,
      );
      await file.rename(_file('index.json').path);
    } on FileSystemException catch (error, stack) {
      _ioWarning('index_save_failed', error, stack);
    }
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _pruneIo;
    await _indexExclusive(_save);
  }

  Future<void> close() async {
    _closed = true;
    _saveTimer?.cancel();
    _saveTimer = null;
    await _pruneIo;
    await _indexExclusive(_save);
    dispose();
  }
}
