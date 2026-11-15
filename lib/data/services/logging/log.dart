import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/data/services/logging/redaction.dart';

export 'package:oho/domain/diagnostics.dart' show LogLevel;

/// Bounded local diagnostics. Credential redaction happens before any output,
/// including the console. Disk failures fall back to in-memory history.
class AppLog extends ChangeNotifier {
  AppLog({this.debugBuild = kDebugMode, this.console = kDebugMode});

  static const maxFileBytes = 2 * 1024 * 1024;
  static const maxFiles = 5;
  static const retention = Duration(days: 7);
  static const _maxQueue = 256;
  static const _maxRecordBytes = 64 * 1024;
  static final _operationKey = Object();
  final _failures = Expando<String>('diagnostic operation');
  Timer? _notification;
  static final _fileName = RegExp(r'^oho-(\d+)-[a-f0-9]+-\d+\.jsonl$');
  static final _identifier = RegExp(r'^[a-z][a-zA-Z0-9_.]{0,79}$');

  static const _sourceErrorCodes = {
    'busy',
    'cancelled',
    'cryptoError',
    'disabled',
    'hostError',
    'invalidData',
    'invalidManifest',
    'invalidPlugin',
    'limitExceeded',
    'loadFailed',
    'networkError',
    'notFound',
    'notReady',
    'runtimeClosed',
    'scriptError',
    'timeout',
    'unsupported',
    'verificationRequired',
    'imageServerError',
    'requestFailed',
    'alreadyInstalled',
  };
  static const _numberFields = {
    'durationMs',
    'status',
    'attempt',
    'count',
    'dropped',
    'messageLength',
    'pages',
    'page',
    'code',
  };
  static const _stringValues = <String, Set<String>>{
    'method': {
      'GET',
      'POST',
      'PUT',
      'PATCH',
      'DELETE',
      'HEAD',
      'OPTIONS',
      'getHome',
      'search',
      'getList',
      'getComic',
      'getRecommendations',
      'getChapter',
      'getGallery',
      'getThumbnails',
      'resolveImage',
      'resolveCover',
      'transformImage',
      'onImageError',
      'getSettings',
      'getListFilters',
      'getFavoriteComics',
      'getFavoriteFolders',
      'getComments',
      'getCommentReplies',
      'resolveInput',
      'formatTagQuery',
      'getFavoriteStates',
      'setFavorite',
      'getCategories',
      'createFavoriteFolder',
      'renameFavoriteFolder',
      'deleteFavoriteFolder',
      'addFavorite',
      'removeFavorite',
      'removeFavoriteRecords',
      'onAction',
      'onSettingChanged',
    },
    'state': {
      'queued',
      'downloading',
      'paused',
      'cancelled',
      'completed',
      'failed',
      'timeout',
    },
    'kind': {
      'home',
      'theme',
      'reader',
      'archive',
      'directory',
      'source',
      'comic_cards',
    },
  };

  final bool debugBuild;
  final bool console;
  late final String sessionId = _randomHex();
  late final List<int> _salt = List.generate(
    32,
    (_) => Random.secure().nextInt(256),
  );
  final _pending = Queue<({String line, LogLevel level, DateTime time})>();
  final _recent = Queue<({String line, DateTime time})>();
  Future<void> _io = Future.value();
  Future<void>? _starting;
  Future<void>? _closing;
  Directory? _directory;
  File? _active;
  int _activeBytes = 0;
  int _sequence = 0;
  int _operations = 0;
  int _records = 0;
  int _revision = 0;
  int get revision => _revision;
  int _clearEpoch = 0;
  int _dropped = 0;
  bool _scheduled = false;
  bool _storageAvailable = false;
  bool _closed = false;
  Timer? _maintenance;
  bool get storageAvailable => _storageAvailable;
  String newOperation() => 'op-${++_operations}';
  String? get currentOperation => Zone.current[_operationKey] as String?;

  /// Session-local pseudonym, not a stable hash of a source/comic/task ID.
  String reference(String value) => Hmac(
    sha256,
    _salt,
  ).convert(utf8.encode(value)).toString().substring(0, 16);

  T inOperation<T>(String id, T Function() action) =>
      runZoned(action, zoneValues: {_operationKey: id});

  /// Records a handled failure where its user-facing context is known.
  /// Re-observing the same exception adds context to its existing operation.
  void failure(
    String scope,
    String title,
    Object error,
    StackTrace stack, {
    String? sourceId,
    String? sourceName,
  }) {
    if (error is SourceException &&
        {'cancelled', 'runtimeClosed'}.contains(error.code)) {
      return;
    }
    record(
      LogLevel.error,
      scope,
      'operation_failed',
      title: title,
      error: error,
      stack: stack,
      sourceId: sourceId,
      sourceName: sourceName,
    );
  }

  void _changed() {
    if (_notification != null || _closed) return;
    // Never notify widgets synchronously from an error caught during build.
    _notification = Timer(Duration.zero, () {
      _notification = null;
      if (!_closed) notifyListeners();
    });
  }

  void record(
    LogLevel level,
    String scope,
    String event, {
    String? operation,
    String? parent,
    String? reference,
    String? sourceId,
    String? sourceName,
    String? message,
    String? title,
    Map<String, Object?> fields = const {},
    Object? error,
    StackTrace? stack,
  }) {
    if (_closed || (level == LogLevel.debug && !debugBuild)) {
      return;
    }
    // Logging must not replace the original failure with a serialization error.
    try {
      if (!_identifier.hasMatch(scope) || !_identifier.hasMatch(event)) return;
      final trackable =
          error != null && error is! String && error is! num && error is! bool;
      final previous = trackable ? _failures[error] : null;
      final cause = error is SourceException ? error.diagnosticOperation : null;
      final effectiveOperation =
          operation ??
          currentOperation ??
          previous ??
          cause ??
          (error == null ? null : newOperation());
      if (trackable && effectiveOperation != null) {
        _failures[error] = effectiveOperation;
      }
      final data = <String, Object?>{
        'time': DateTime.now().toUtc().toIso8601String(),
        'level': level.name,
        'scope': scope,
        'event': event,
        'session': sessionId,
        'id': '$sessionId-${++_records}',
      };
      for (final entry in {
        'operation': effectiveOperation,
        'parent': parent,
        'causeOperation': cause != effectiveOperation ? cause : null,
      }.entries) {
        if (entry.value != null && RegExp(r'^op-\d+$').hasMatch(entry.value!)) {
          data[entry.key] = entry.value;
        }
      }
      if (reference != null && RegExp(r'^[a-f0-9]{16}$').hasMatch(reference)) {
        data['reference'] = reference;
      }
      if (sourceId != null) {
        data['sourceId'] = LogRedaction.text(sourceId, limit: 256);
      }
      if (sourceName != null) {
        data['sourceName'] = LogRedaction.text(sourceName, limit: 256);
      }
      if (message != null) data['message'] = LogRedaction.text(message);
      if (title != null) data['title'] = LogRedaction.text(title, limit: 256);
      final safe = <String, Object?>{};
      for (final entry in fields.entries.take(16)) {
        final value = entry.value;
        if (_numberFields.contains(entry.key) &&
            value is num &&
            value.isFinite) {
          safe[entry.key] = value;
        } else if (value is String) {
          if (entry.key == 'url' || entry.key == 'finalUrl') {
            safe[entry.key] = LogRedaction.text(LogRedaction.url(value));
          } else if ((_stringValues[entry.key]?.contains(value) ?? false)) {
            safe[entry.key] = value;
          }
        }
      }
      if (safe.isNotEmpty) data['fields'] = safe;
      if (error != null) {
        data['error'] = LogRedaction.text(
          error is FormatException
              ? '${error.message} (offset: ${error.offset})'
              : error.toString(),
        );
        if (error is SourceException && error.stack != null) {
          data['sourceStack'] = LogRedaction.text(error.stack!, limit: 12000);
        }
        final type = error.runtimeType.toString();
        data['errorType'] =
            RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]{0,79}$').hasMatch(type)
            ? type
            : 'Exception';
        if (error is SourceException &&
            _sourceErrorCodes.contains(error.code)) {
          data['errorCode'] = error.code;
        } else if (error is FileSystemException && error.osError != null) {
          data['osErrorCode'] = error.osError!.errorCode;
        }
      }
      if (stack != null) {
        data['stack'] = LogRedaction.text(stack.toString(), limit: 12000);
      }
      var line = '${jsonEncode(data)}\n';
      // Bound UTF-8 bytes, not just characters. Preserve a usable failure even
      // when script text or stacks contain multi-byte characters.
      while (utf8.encode(line).length > _maxRecordBytes) {
        data['truncated'] = true;
        void shorten(Map map) {
          for (final key in map.keys.toList()) {
            final value = map[key];
            if (value is String && value.length > 512) {
              map[key] =
                  '${value.substring(0, value.length ~/ 2)}\n[truncated]';
            } else if (value is Map) {
              shorten(value);
            }
          }
        }

        shorten(data);
        line = '${jsonEncode(data)}\n';
      }
      final time = DateTime.now();
      _revision++;
      _changed();
      _recent.add((line: line, time: time));
      if (_recent.length > 128) _recent.removeFirst();
      if (console) {
        developer.log(
          line.trimRight(),
          name: 'oho.$scope',
          level: switch (level) {
            LogLevel.debug => 500,
            LogLevel.info => 800,
            LogLevel.warning => 900,
            LogLevel.error => 1000,
          },
        );
      }
      if (_pending.length >= _maxQueue) {
        if (level.index < LogLevel.warning.index) {
          _dropped++;
          return;
        }
        final low = _pending
            .where((r) => r.level.index < LogLevel.warning.index)
            .firstOrNull;
        if (low != null) {
          _pending.remove(low);
        } else {
          _pending.removeFirst();
        }
        _dropped++;
      }
      _pending.add((line: line, level: level, time: time));
      _scheduleDrain();
    } catch (_) {
      // Diagnostics are best effort, including formatting and console output.
    }
  }

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _io.then((_) => action());
    _io = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  /// Starts independently of database/bootstrap. Failure retains memory logs.
  Future<void> start({Directory? directory}) =>
      _starting ??= _exclusive(() async {
        if (_closed) return;
        try {
          _directory =
              directory ??
              Directory(
                p.join((await getApplicationSupportDirectory()).path, 'logs'),
              );
          await _directory!.create(recursive: true);
          _storageAvailable = true;
          await _prune();
          await _drain();
        } catch (_) {
          _storageAvailable = false;
        }
        if (!_closed) {
          _maintenance = Timer.periodic(const Duration(minutes: 1), (_) {
            unawaited(flush());
            unawaited(_exclusive(_cleanTemporaryExports));
          });
          unawaited(_exclusive(_cleanTemporaryExports));
          notifyListeners();
        }
      });

  void _scheduleDrain() {
    if (_scheduled || !_storageAvailable || _closed) return;
    _scheduled = true;
    scheduleMicrotask(() async {
      try {
        await _exclusive(_drain);
      } finally {
        _scheduled = false;
        if (_pending.isNotEmpty && _storageAvailable && !_closed) {
          _scheduleDrain();
        }
      }
    });
  }

  Future<List<File>> _files() async {
    final result = <File>[];
    if (_directory == null) return result;
    await for (final entity in _directory!.list(followLinks: false)) {
      if (entity is File && _fileName.hasMatch(p.basename(entity.path))) {
        result.add(entity);
      }
    }
    result.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    return result;
  }

  Future<void> _prune() async {
    final files = await _files();
    final cutoff = DateTime.now().subtract(retention);
    for (final file in files.toList()) {
      // Use the creation timestamp in our filename. Appending must not extend
      // the retention of earlier records in a long-lived, low-volume session.
      final created =
          int.tryParse(_fileName.firstMatch(p.basename(file.path))![1]!) ?? 0;
      if (created < cutoff.millisecondsSinceEpoch) {
        await file.delete();
        _revision++;
        files.remove(file);
        if (_active?.path == file.path) _active = null;
      }
    }
    while (files.length > maxFiles) {
      // A backwards wall-clock adjustment must not prune the new active file.
      final file = files.firstWhere((file) => file.path != _active?.path);
      files.remove(file);
      await file.delete();
      _revision++;
      record(
        LogLevel.warning,
        'logging',
        'history_trimmed',
        title: 'Older diagnostic history removed at the storage limit',
      );
      if (_active?.path == file.path) _active = null;
    }
  }

  Future<void> _drain() async {
    final cutoff = DateTime.now().subtract(retention);
    _recent.removeWhere((r) => r.time.isBefore(cutoff));
    _pending.removeWhere((r) => r.time.isBefore(cutoff));
    if (!_storageAvailable) return;
    try {
      if (_dropped > 0) {
        if (_pending.length == _maxQueue) {
          final low = _pending
              .where((r) => r.level.index < LogLevel.warning.index)
              .firstOrNull;
          if (low != null) {
            _pending.remove(low);
          } else {
            _pending.removeFirst();
          }
          _dropped++;
        }
        final count = _dropped;
        _dropped = 0;
        record(
          LogLevel.warning,
          'logging',
          'records_dropped',
          fields: {'dropped': count},
        );
      }
      // Do not let a continuous producer starve clear/export/close operations.
      var budget = _pending.length;
      while (_pending.isNotEmpty && budget > 0) {
        final batch = StringBuffer();
        var bytes = 0;
        while (_pending.isNotEmpty && budget > 0 && bytes < 60 * 1024) {
          budget--;
          final line = _pending.removeFirst().line;
          bytes += utf8.encode(line).length;
          batch.write(line);
        }
        if (_active == null || _activeBytes + bytes > maxFileBytes) {
          _active = File(
            p.join(
              _directory!.path,
              'oho-${DateTime.now().millisecondsSinceEpoch}-$sessionId-${++_sequence}.jsonl',
            ),
          );
          _activeBytes = 0;
          await _active!.writeAsString('');
          await _prune();
        }
        await _active!.writeAsString(
          batch.toString(),
          mode: FileMode.append,
          flush: true,
        );
        _activeBytes += bytes;
      }
    } catch (_) {
      _storageAvailable = false;
      _active = null;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> flush() => _exclusive(() async {
    await _drain();
    if (_storageAvailable) {
      try {
        await _prune();
        await _drain();
      } catch (_) {
        /* Try again on the next maintenance pass. */
      }
    }
  });

  /// Serializes deletion with drains/snapshots; clears buffered records too.
  Future<void> clear() => _exclusive(() async {
    _clearEpoch++;
    _revision++;
    _pending.clear();
    _recent.clear();
    _dropped = 0;
    _active = null;
    _activeBytes = 0;
    for (final file in await _files()) {
      await file.delete();
    }
    if (_directory != null) _storageAvailable = true;
    final temporary = Directory(
      p.join((await getTemporaryDirectory()).path, 'oho_diagnostics'),
    );
    if (await temporary.exists()) await _cleanExports(temporary, all: true);
    if (!_closed) notifyListeners();
  });

  /// Reads a coherent, bounded snapshot serialized with writes and deletion.
  /// Recent memory records also cover a partially failed disk write.
  Future<({int epoch, List<String> lines, bool storageAvailable})> snapshot() =>
      _exclusive(() async {
        await _drain();
        final lines = <String>{};
        var readable = _storageAvailable;
        try {
          await _prune();
          for (final file in await _files()) {
            try {
              if (await file.length() > maxFileBytes) continue;
              lines.addAll(
                const LineSplitter().convert(
                  await file.readAsString(
                    encoding: const Utf8Codec(allowMalformed: true),
                  ),
                ),
              );
            } catch (_) {
              // One unreadable file must not hide other sessions.
              readable = false;
            }
          }
        } catch (_) {
          readable = false;
        }
        lines.addAll(_recent.map((r) => r.line.trimRight()));
        return (
          epoch: _clearEpoch,
          lines: List<String>.unmodifiable(lines),
          storageAvailable: readable,
        );
      });

  /// Rejects an export whose snapshot was invalidated by a concurrent clear.
  Future<File> saveExport(String text, {required int epoch}) =>
      _exclusive(() async {
        if (epoch != _clearEpoch) throw StateError('日志已清空，请重新导出');
        final directory = Directory(
          p.join((await getTemporaryDirectory()).path, 'oho_diagnostics'),
        );
        await directory.create(recursive: true);
        await _cleanExports(directory, all: true);
        final file = File(
          p.join(
            directory.path,
            'oho-logs-${DateTime.now().microsecondsSinceEpoch}.txt',
          ),
        );
        await file.writeAsString(text, flush: true);
        return file;
      });

  static Future<void> _cleanTemporaryExports() async {
    try {
      final directory = Directory(
        p.join((await getTemporaryDirectory()).path, 'oho_diagnostics'),
      );
      if (await directory.exists()) {
        await _cleanExports(directory, expiredOnly: true);
      }
    } catch (_) {
      /* Temporary cleanup must not affect application resources. */
    }
  }

  static Future<void> _cleanExports(
    Directory directory, {
    bool all = false,
    bool expiredOnly = false,
  }) async {
    final files = <File>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File &&
          RegExp(r'^oho-logs-\d+\.txt$').hasMatch(p.basename(entity.path))) {
        files.add(entity);
      }
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    for (var i = 0; i < files.length; i++) {
      if (all ||
          (!expiredOnly && i < files.length - 1) ||
          (await files[i].stat()).modified.isBefore(
            DateTime.now().subtract(const Duration(days: 1)),
          )) {
        await files[i].delete();
      }
    }
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    if (_closed) return;
    _maintenance?.cancel();
    record(LogLevel.info, 'app', 'logging_stopped');
    _closed = true;
    _notification?.cancel();
    _notification = null;
    await flush();
    super.dispose();
  }
}

String _randomHex() {
  final random = Random.secure();
  return List.generate(
    8,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
