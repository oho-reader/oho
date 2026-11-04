import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../models/comics/comics.dart';
import '../../models/comics/pagination.dart';

/// Shared session snapshots and bounded, demand-loaded covers. Only comics
/// retained by library records have durable metadata and sliding-expiry covers.
class ComicCache extends ChangeNotifier {
  ComicCache({
    this.directory,
    this.maxCoverBytes = 200 * 1024 * 1024,
    this.coverLifetime = const Duration(days: 7),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Directory? directory;
  final int maxCoverBytes;
  final Duration coverLifetime;
  final DateTime Function() _now;
  final _comics = <String, Map<String, Object?>>{};
  final _lists = <String, Map<String, Object?>>{};
  final _cursorLists = <String, ComicCursorCache>{};

  /// Cursor snapshots have session lifetime, no TTL or list-count eviction.
  /// Include source revision and complete list context in the key.
  ComicCursorCache cursorList(List<Object?> context) =>
      _cursorLists.putIfAbsent(
        jsonEncode([...context, sourceEpoch(context.first as String)]),
        () => ComicCursorCache(),
      );

  /// Mutations/manual refresh invalidate head freshness, not session contents.
  void refreshCursorHeads(String source, {required String kind}) {
    for (final entry in _cursorLists.entries) {
      final context = jsonDecode(entry.key) as List;
      if (context[0] == source && context[2] == kind) {
        entry.value.refreshHead = true;
      }
    }
  }

  final _covers = <String, Map<String, Object?>>{};
  final _revisions = <String, String>{};
  final _sourceEpochs = <String, int>{};
  final _comicEpochs = <String, int>{};
  final _memory = <String, Uint8List>{};
  final _pending = <String, Future<Uint8List>>{};
  final _retained = <String>{};
  Future<void> _io = Future.value();
  Timer? _expiry;
  Timer? _saveTimer;
  bool _closed = false;
  bool _notificationPending = false;

  String _name(String key) => sha256.convert(utf8.encode(key)).toString();
  File _file(String name) => File(p.join(directory!.path, name));
  int get _time => _now().millisecondsSinceEpoch;

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _io.then((_) => action());
    _io = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> initialize() async {
    if (directory == null) return;
    try {
      await directory!.create(recursive: true);
      final index = jsonDecode(await _file('index.json').readAsString()) as Map;
      if (index['version'] != 2) throw const FormatException('Old cache');
      void restore(String key, Map<String, Map<String, Object?>> target) {
        for (final entry in (index[key] as Map).entries) {
          target[entry.key as String] = Map<String, Object?>.from(
            entry.value as Map,
          );
        }
      }

      restore('comics', _comics);
      restore('covers', _covers);
      _retained.addAll(_comics.keys);
      _retained.addAll(_covers.keys);
      _revisions.addAll(Map<String, String>.from(index['revisions'] as Map));
    } catch (_) {
      // Missing/corrupt cache never prevents the application from starting.
      _comics.clear();
      _lists.clear();
      _covers.clear();
      _revisions.clear();
      _retained.clear();
    }
    await _exclusive(() async {
      await _prune();
      // Remove interrupted writes and files no longer referenced by the index.
      final retained = _covers.keys.map(_name).toSet();
      try {
        await for (final entity in directory!.list()) {
          final name = p.basename(entity.path);
          if (entity is File &&
              name != 'index.json' &&
              !retained.contains(name)) {
            await entity.delete();
          }
        }
      } on FileSystemException catch (_) {}
    });
  }

  /// Reconciles the union of all durable business records. Promotion reuses
  /// existing bytes; removing the last owner keeps only a session copy.
  void retain(Set<String> keys) {
    if (_closed || setEquals(keys, _retained)) return;
    _retained
      ..clear()
      ..addAll(keys);
    unawaited(
      _exclusive(() async {
        for (final key in _covers.keys.toList()) {
          final info = _covers[key];
          if (info == null) continue;
          final persistent = info['persistent'] == true;
          if (_retained.contains(key) == persistent) continue;
          if (_retained.contains(key)) {
            final bytes = _memory[key];
            if (bytes != null) await _persistCover(key, info, bytes);
          } else {
            Uint8List? bytes = _memory[key];
            if (directory != null) {
              try {
                bytes ??= await _file(_name(key)).readAsBytes();
                await _file(_name(key)).delete();
              } on FileSystemException catch (_) {}
            }
            info['persistent'] = false;
            if (bytes == null || !_keepBytes(key, bytes)) {
              _covers.remove(key);
            }
          }
        }
        await _prune();
        _scheduleSave();
      }),
    );
  }

  Future<void> _persistCover(
    String key,
    Map<String, Object?> info,
    Uint8List bytes,
  ) async {
    if (directory == null) return;
    try {
      final temporary = _file('${_name(key)}.tmp');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(_file(_name(key)).path);
      info['persistent'] = true;
    } on FileSystemException catch (_) {
      // A failed promotion leaves the session copy usable.
    }
  }

  /// Called only for a cover actually visible on the active route. Peeking
  /// during widget builds must not extend the lifetime of offscreen entries.
  void touch(ComicSummary comic, String revision) {
    final info = _covers[comic.identity.key];
    if (info == null ||
        info['url'] != comic.coverUrl ||
        info['revision'] != revision ||
        _expired(info)) {
      return;
    }
    info['used'] = _time;
    final bytes = _memory.remove(comic.identity.key);
    if (bytes != null) _memory[comic.identity.key] = bytes;
    _scheduleSave();
    unawaited(_exclusive(_prune));
  }

  bool _expired(Map<String, Object?> info) =>
      info['persistent'] == true &&
      _time - (info['used'] as int) >= coverLifetime.inMilliseconds;

  ComicSummary resolve(ComicSummary fallback) {
    final data = _comics[fallback.identity.key];
    return data == null
        ? fallback
        : ComicSummary.fromJson(fallback.sourceId, {
            ...fallback.toJson(),
            ...data,
          });
  }

  ComicSummary? summary(ComicIdentity identity) {
    final data = _comics[identity.key];
    return data == null ? null : ComicSummary.fromJson(identity.source, data);
  }

  ComicDetails? details(ComicIdentity identity) {
    final data = _comics[identity.key];
    final comic = summary(identity);
    return data == null || comic == null
        ? null
        : ComicDetails.merge(comic, data);
  }

  bool hasRecentDetails(ComicIdentity identity) {
    final time = _comics[identity.key]?['_detailsAt'] as int?;
    return time != null && _time - time < coverLifetime.inMilliseconds;
  }

  /// Call only for fresh source responses. Omitted fields retain their values;
  /// explicit nulls retain the source contract's clearing semantics.
  void remember(String source, Map data, {bool details = false}) {
    final identity = ComicIdentity(source, data['id'] as String);
    final merged = <String, Object?>{
      ...?_comics[identity.key],
      ...Map<String, Object?>.from(data),
      if (details) '_detailsAt': _time,
    };
    ComicSummary.fromJson(source, merged);
    if (jsonEncode(_comics[identity.key]) == jsonEncode(merged)) return;
    final oldUrl = _comics[identity.key]?['coverUrl'];
    _comics[identity.key] = merged;
    if (data.containsKey('coverUrl') && oldUrl != data['coverUrl']) {
      unawaited(
        _exclusive(() async {
          final cover = _covers[identity.key];
          if (cover != null && cover['url'] != merged['coverUrl']) {
            await _removeCover(identity.key);
          }
        }),
      );
    }
    _changed();
  }

  int comicEpoch(ComicIdentity comic) => _comicEpochs[comic.key] ?? 0;

  /// Publish a fully fetched manual refresh. Older cover requests cannot replace
  /// the new bytes, even when the source reused the same URL.
  Future<void> replaceDetails(
    ComicDetails details,
    String revision,
    Uint8List? bytes,
  ) => _exclusive(() async {
    final comic = details.summary;
    final key = comic.identity.key;
    _comicEpochs[key] = comicEpoch(comic.identity) + 1;
    _comics[key] = {
      ...comic.toJson(),
      'description': details.description,
      'status': details.status,
      'related': [for (final item in details.related) item.toJson()],
      '_detailsAt': _time,
    };
    await _removeCover(key);
    if (bytes != null && bytes.length <= maxCoverBytes) {
      final info = <String, Object?>{
        'url': comic.coverUrl,
        'revision': revision,
        'used': _time,
        'size': bytes.length,
        'persistent': false,
      };
      if (_retained.contains(key)) await _persistCover(key, info, bytes);
      if (_keepBytes(key, bytes) || info['persistent'] == true) {
        _covers[key] = info;
      }
    }
    await _prune();
    _changed();
  });

  /// Changes even when a source is removed and re-enabled at the same revision.
  int sourceEpoch(String source) => _sourceEpochs[source] ?? 0;

  void syncSources(Map<String, String> revisions) {
    final changed = _revisions.keys
        .where((id) => revisions[id] != _revisions[id])
        .toSet();
    _revisions
      ..clear()
      ..addAll(revisions);
    if (changed.isEmpty) return;
    for (final source in changed) {
      _sourceEpochs[source] = (_sourceEpochs[source] ?? 0) + 1;
    }
    for (final entry in _comics.entries) {
      if (changed.contains((jsonDecode(entry.key) as List).first)) {
        entry.value.remove('_detailsAt');
      }
    }
    _lists.removeWhere((_, value) => changed.contains(value['source']));
    unawaited(
      _exclusive(() async {
        for (final key in _covers.keys.toList()) {
          if (changed.contains((jsonDecode(key) as List).first)) {
            await _removeCover(key);
          }
        }
      }),
    );
    _changed();
  }

  Map<String, Object?>? list(String key) =>
      _lists[key]?['data'] as Map<String, Object?>?;
  bool stale(String key) =>
      _time - (_lists[key]?['time'] as int? ?? 0) >=
      const Duration(minutes: 15).inMilliseconds;

  void putList(String key, String source, Map<String, Object?> data) {
    _lists.remove(key);
    _lists[key] = {'source': source, 'time': _time, 'data': data};
    // Bound browsing snapshots independently of the cover byte budget.
    while (_lists.length > 256) {
      _lists.remove(_lists.keys.first);
    }
    _scheduleSave();
  }

  void invalidateLists(bool Function(String key) matches) {
    _lists.removeWhere((key, _) => matches(key));
    _scheduleSave();
  }

  Uint8List? peekCover(ComicSummary comic, String revision) {
    final info = _covers[comic.identity.key];
    if (info == null ||
        info['url'] != comic.coverUrl ||
        info['revision'] != revision ||
        _expired(info)) {
      return null;
    }
    return _memory[comic.identity.key];
  }

  bool _keepBytes(String key, Uint8List bytes) {
    _memory.remove(key);
    final limit = maxCoverBytes < 32 * 1024 * 1024
        ? maxCoverBytes
        : 32 * 1024 * 1024;
    if (bytes.length > limit) return false;
    var size = _memory.values.fold<int>(
      bytes.length,
      (size, bytes) => size + bytes.length,
    );
    while (size > limit && _memory.isNotEmpty) {
      final oldest = _memory.keys.first;
      size -= _memory.remove(oldest)!.length;
      if (_covers[oldest]?['persistent'] != true) _covers.remove(oldest);
    }
    _memory[key] = bytes;
    return true;
  }

  Future<Uint8List> cover(
    ComicSummary comic,
    String revision,
    Future<Uint8List> Function() fetch,
  ) {
    final key = comic.identity.key;
    final epoch = _sourceEpochs[comic.sourceId] ?? 0;
    final comicEpoch = this.comicEpoch(comic.identity);
    final request = jsonEncode([
      key,
      revision,
      comic.coverUrl,
      epoch,
      comicEpoch,
    ]);
    return _pending.putIfAbsent(
      request,
      () => _loadCover(comic, revision, fetch, request, epoch, comicEpoch),
    );
  }

  Future<Uint8List> _loadCover(
    ComicSummary comic,
    String revision,
    Future<Uint8List> Function() fetch,
    String request,
    int epoch,
    int comicEpoch,
  ) async {
    final key = comic.identity.key;
    try {
      final cached = await _exclusive(() async {
        await _prune();
        final info = _covers[key];
        if (info == null) return null;
        if (info['revision'] != revision || info['url'] != comic.coverUrl) {
          await _removeCover(key);
          return null;
        }
        try {
          final bytes =
              _memory[key] ??
              (directory == null || info['persistent'] != true
                  ? null
                  : await _file(_name(key)).readAsBytes());
          if (bytes == null) {
            await _removeCover(key);
            return null;
          }
          _keepBytes(key, bytes);
          // A cache read from a visible thumbnail also counts as an access.
          info['used'] = _time;
          await _prune();
          _scheduleSave();
          return bytes;
        } on FileSystemException catch (_) {
          await _removeCover(key);
          return null;
        }
      });
      if (cached != null) return cached;
      final bytes = await fetch();
      await _exclusive(() async {
        // Do not publish a response invalidated while transport was in flight.
        final latest = _comics[key];
        if (this.comicEpoch(comic.identity) != comicEpoch ||
            (_sourceEpochs[comic.sourceId] ?? 0) != epoch ||
            (_revisions.containsKey(comic.sourceId) &&
                _revisions[comic.sourceId] != revision) ||
            (latest != null &&
                latest.containsKey('coverUrl') &&
                latest['coverUrl'] != comic.coverUrl) ||
            _closed) {
          return;
        }
        if (bytes.length > maxCoverBytes) return;
        final info = <String, Object?>{
          'url': comic.coverUrl,
          'revision': revision,
          'used': _time,
          'size': bytes.length,
          'persistent': false,
        };
        if (_retained.contains(key)) await _persistCover(key, info, bytes);
        if (_keepBytes(key, bytes) || info['persistent'] == true) {
          _covers[key] = info;
        }
        await _prune();
        _scheduleSave();
      });
      return bytes;
    } finally {
      _pending.remove(request);
    }
  }

  Future<void> _removeCover(String key) async {
    _covers.remove(key);
    _memory.remove(key);
    if (directory != null) {
      try {
        final file = _file(_name(key));
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (_) {}
    }
    _scheduleSave();
  }

  Future<void> _prune() async {
    for (final key in _covers.keys.toList()) {
      if (_expired(_covers[key]!)) {
        await _removeCover(key);
      }
    }
    final persistent = _covers.keys
        .where((key) => _covers[key]!['persistent'] == true)
        .toList();
    var size = persistent.fold<int>(
      0,
      (sum, key) => sum + (_covers[key]!['size'] as int),
    );
    final oldest = persistent
      ..sort(
        (a, b) =>
            (_covers[a]!['used'] as int).compareTo(_covers[b]!['used'] as int),
      );
    for (final key in oldest) {
      if (size <= maxCoverBytes) break;
      size -= _covers[key]!['size'] as int;
      await _removeCover(key);
    }
    _expiry?.cancel();
    final retained = _covers.values.where((info) => info['persistent'] == true);
    if (!_closed && retained.isNotEmpty) {
      final next =
          retained
              .map((v) => v['used'] as int)
              .reduce((a, b) => a < b ? a : b) +
          coverLifetime.inMilliseconds;
      _expiry = Timer(
        Duration(
          milliseconds: (next - _time).clamp(1, coverLifetime.inMilliseconds),
        ),
        () {
          unawaited(_exclusive(_prune));
        },
      );
    }
  }

  void _changed() {
    _scheduleSave();
    if (_notificationPending || _closed) return;
    _notificationPending = true;
    scheduleMicrotask(() {
      _notificationPending = false;
      if (!_closed) notifyListeners();
    });
  }

  void _scheduleSave() {
    if (directory == null || _closed || _saveTimer != null) return;
    _saveTimer = Timer(const Duration(milliseconds: 100), () {
      _saveTimer = null;
      unawaited(_exclusive(_save));
    });
  }

  Future<void> _save() async {
    if (directory == null) return;
    try {
      final file = _file('index.tmp');
      await file.writeAsString(
        jsonEncode({
          'version': 2,
          'comics': {
            for (final entry in _comics.entries)
              if (_retained.contains(entry.key)) entry.key: entry.value,
          },
          'covers': {
            for (final entry in _covers.entries)
              if (_retained.contains(entry.key) &&
                  entry.value['persistent'] == true)
                entry.key: entry.value,
          },
          'revisions': _revisions,
        }),
        flush: true,
      );
      await file.rename(_file('index.json').path);
    } on FileSystemException catch (_) {}
  }

  Future<void> flush() => _exclusive(_save);

  Future<void> close() async {
    _closed = true;
    _expiry?.cancel();
    _saveTimer?.cancel();
    await flush();
    dispose();
  }
}
