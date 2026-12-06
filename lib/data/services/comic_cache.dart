import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/comic.dart';
import 'package:path/path.dart' as p;

enum CursorListKind { list, search, favorites }

/// Typed key for session-scoped cursor pagination caches.
final class CursorListKey {
  const CursorListKey._({
    required this.sourceId,
    required this.revision,
    required this.kind,
    required this.scope,
  });

  factory CursorListKey.list({
    required String sourceId,
    required String revision,
    required Map<String, Object?> target,
    Map<String, Object?>? baseFilters,
    Map<String, Object?> filters = const {},
  }) => CursorListKey._(
    sourceId: sourceId,
    revision: revision,
    kind: CursorListKind.list,
    scope: [target, baseFilters, filters],
  );

  factory CursorListKey.search({
    required String sourceId,
    required String revision,
    required String query,
    Map<String, Object?> filters = const {},
  }) => CursorListKey._(
    sourceId: sourceId,
    revision: revision,
    kind: CursorListKind.search,
    scope: [query, filters],
  );

  factory CursorListKey.favorites({
    required String sourceId,
    required String revision,
    required String folderId,
  }) => CursorListKey._(
    sourceId: sourceId,
    revision: revision,
    kind: CursorListKind.favorites,
    scope: [folderId],
  );

  final String sourceId;
  final String revision;
  final CursorListKind kind;
  final List<Object?> scope;
}

Object? canonicalCacheValue(Object? value) {
  if (value is Map) {
    return {
      for (final key in value.keys.cast<String>().toList()..sort())
        key: canonicalCacheValue(value[key]),
    };
  }
  if (value is List) return value.map(canonicalCacheValue).toList();
  return value;
}

class _CursorListEntry {
  _CursorListEntry(this.sourceId, this.kind) : cache = ComicCursorCache();
  final String sourceId;
  final CursorListKind kind;
  final ComicCursorCache cache;
}

/// Independent list, cursor, and detail metadata snapshots.
/// Only comics retained by library records persist durable details.
class ComicCache extends ChangeNotifier {
  ComicCache({this.directory, this.log, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Directory? directory;
  final AppLog? log;
  final DateTime Function() _now;
  DateTime? _lastIoWarning;

  void _ioWarning(String event, Object error, StackTrace stack) {
    final now = _now();
    if (_lastIoWarning != null &&
        now.difference(_lastIoWarning!) < const Duration(minutes: 1)) {
      return;
    }
    _lastIoWarning = now;
    log?.warning('cache', 'Comic cache $event', error: error, stack: stack);
  }

  final _details = <String, Map<String, Object?>>{};
  final _lists = <String, Map<String, Object?>>{};
  final _cursorLists = <String, _CursorListEntry>{};
  final _revisions = <String, String>{};
  final _sourceEpochs = <String, int>{};
  final _comicEpochs = <String, int>{};
  final _retained = <String>{};

  Future<void> _io = Future.value();
  Timer? _saveTimer;
  bool _closed = false;
  bool _notificationPending = false;

  File _file(String name) => File(p.join(directory!.path, name));
  int get _time => _now().millisecondsSinceEpoch;

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _io.then((_) => action());
    _io = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        _ioWarning('background_io_failed', error, stack);
      },
    );
    return result;
  }

  /// Cursor snapshots have session lifetime, no TTL or list-count eviction.
  /// Include source revision and complete list context in the key.
  ComicCursorCache cursorList(CursorListKey key) {
    final encoded = jsonEncode([
      key.sourceId,
      key.revision,
      key.kind.name,
      canonicalCacheValue(key.scope),
      sourceEpoch(key.sourceId),
    ]);
    return _cursorLists
        .putIfAbsent(encoded, () => _CursorListEntry(key.sourceId, key.kind))
        .cache;
  }

  /// Mutations/manual refresh invalidate head freshness, not session contents.
  void refreshCursorHeads(String sourceId, {required CursorListKind kind}) {
    for (final entry in _cursorLists.values) {
      if (entry.sourceId == sourceId && entry.kind == kind) {
        entry.cache.refreshHead = true;
      }
    }
  }

  Future<void> initialize() async {
    if (directory == null) return;
    var migratedFromV2 = false;
    try {
      await directory!.create(recursive: true);
      final index = jsonDecode(await _file('index.json').readAsString()) as Map;
      final version = index['version'];
      if (version != 2 && version != 3) {
        throw const FormatException('Old cache');
      }
      migratedFromV2 = version == 2;
      for (final entry in (index['details'] as Map).entries) {
        _details[entry.key as String] = Map<String, Object?>.from(
          entry.value as Map,
        );
      }
      _retained.addAll(_details.keys);
      _revisions.addAll(Map<String, String>.from(index['revisions'] as Map));
    } catch (_) {
      // Missing/corrupt cache never prevents the application from starting.
      _details.clear();
      _lists.clear();
      _revisions.clear();
      _retained.clear();
    }
    await _exclusive(() async {
      // Clean legacy cover files and interrupted writes left in comic_cache/.
      try {
        await for (final entity in directory!.list(followLinks: false)) {
          final name = p.basename(entity.path);
          if (entity is File && name != 'index.json') {
            await entity.delete();
          }
        }
      } on FileSystemException catch (_) {}
      if (migratedFromV2) await _save();
    });
  }

  void retain(Set<String> keys) {
    if (_closed || setEquals(keys, _retained)) return;
    _retained
      ..clear()
      ..addAll(keys);
    _scheduleSave();
  }

  ComicDetails? details(ComicIdentity identity) {
    final data = _details[identity.key];
    return data == null
        ? null
        : ComicDetails.merge(
            ComicSummary.fromJson(identity.source, data),
            data,
          );
  }

  /// Call only for fresh source responses. Omitted fields retain their values;
  /// explicit nulls retain the source contract's clearing semantics.
  void rememberDetails(String source, Map data) {
    final identity = ComicIdentity(source, data['id'] as String);
    final merged = <String, Object?>{
      ...?_details[identity.key],
      ...Map<String, Object?>.from(data),
    };
    ComicSummary.fromJson(source, merged);
    if (jsonEncode(_details[identity.key]) == jsonEncode(merged)) return;
    _details.remove(identity.key);
    _details[identity.key] = merged;
    _evictUnretainedDetails();
    _changed();
  }

  void _evictUnretainedDetails() {
    const maxUnretained = 300;
    var unretained = 0;
    for (final key in _details.keys) {
      if (!_retained.contains(key)) unretained++;
    }
    if (unretained <= maxUnretained) return;
    final toRemove = <String>[];
    for (final key in _details.keys) {
      if (!_retained.contains(key)) {
        toRemove.add(key);
        unretained--;
        if (unretained <= maxUnretained) break;
      }
    }
    for (final key in toRemove) {
      _details.remove(key);
    }
  }

  int comicEpoch(ComicIdentity comic) => _comicEpochs[comic.key] ?? 0;

  /// Publishes a fully fetched manual refresh for cached detail metadata.
  Future<void> replaceDetails(ComicDetails details) => _exclusive(() async {
    final comic = details.summary;
    final key = comic.identity.key;
    _comicEpochs[key] = comicEpoch(comic.identity) + 1;
    _details[key] = {
      ...comic.toJson(),
      'detailSubtitle': details.detailSubtitle,
      'description': details.description,
      'status': details.status,
    };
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
    _lists.removeWhere((_, value) => changed.contains(value['source']));
    _cursorLists.removeWhere((_, entry) => changed.contains(entry.sourceId));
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
    // Bound browsing snapshots independently of cover storage.
    while (_lists.length > 256) {
      _lists.remove(_lists.keys.first);
    }
  }

  void invalidateLists(bool Function(String key) matches) {
    _lists.removeWhere((key, _) => matches(key));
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
    _saveTimer = Timer(const Duration(milliseconds: 500), () {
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
          'version': 3,
          'details': {
            for (final entry in _details.entries)
              if (_retained.contains(entry.key)) entry.key: entry.value,
          },
          'revisions': _revisions,
        }),
        flush: true,
      );
      await file.rename(_file('index.json').path);
    } on FileSystemException catch (error, stack) {
      _ioWarning('index_save_failed', error, stack);
    }
  }

  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    return _exclusive(_save);
  }

  Future<void> close() async {
    _closed = true;
    _saveTimer?.cancel();
    _saveTimer = null;
    await _exclusive(_save);
    dispose();
  }
}
