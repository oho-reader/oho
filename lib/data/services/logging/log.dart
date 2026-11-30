import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log_value.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/domain/source.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

export 'package:oho/domain/diagnostics.dart' show LogLevel;

typedef _Record = ({String line, DateTime time, int bytes});

/// Flat, bounded local diagnostic logger with session-scoped verbose mode.
class AppLog extends ChangeNotifier {
  AppLog({
    this.debugBuild = kDebugMode,
    this.console = kDebugMode,
    this._verbose = false,
  });

  static const maxFileBytes = 2 * 1024 * 1024;
  static const maxFiles = 5;
  static const retention = Duration(days: 7);
  static const maxRecordBytes = 64 * 1024;
  static const _maxQueue = 256;
  static const _maxRecent = 256;
  static const _maxMemoryBytes = 4 * 1024 * 1024;

  static final _fileName = RegExp(r'^oho-v4-(\d+)-[a-f0-9]+-\d+\.jsonl$');
  static final _legacyFileName = RegExp(r'^oho-\d+-[a-f0-9]+-\d+\.jsonl$');

  final bool debugBuild;
  final bool console;
  bool _verbose;

  bool get verbose => _verbose;
  set verbose(bool value) {
    if (_verbose == value) return;
    _verbose = value;
    _changed();
  }

  late final String sessionId = _randomHex();
  final _loggedErrors = Expando<bool>('logged error');
  final _pending = Queue<_Record>();
  final _recent = Queue<_Record>();
  List<_Record>? _writing;
  int _writingBytes = 0;
  Future<void> _io = Future.value();
  Future<void>? _starting;
  Future<void>? _closing;
  Directory? _directory;
  File? _active;
  Timer? _notification;
  Timer? _maintenance;
  int _activeBytes = 0;
  int _pendingBytes = 0;
  int _recentBytes = 0;
  int _sequence = 0;
  int _records = 0;
  int _revision = 0;
  int _clearEpoch = 0;
  bool _scheduled = false;
  bool _storageAvailable = false;
  bool _closed = false;

  int get revision => _revision;
  bool get storageAvailable => _storageAvailable;

  static bool isCancelled(Object error) =>
      error is SourceException &&
      const {'cancelled', 'runtimeClosed'}.contains(error.code);

  static bool _isPrimitive(Object error) =>
      error is String || error is num || error is bool;

  bool isLogged(Object error) =>
      !_isPrimitive(error) && _loggedErrors[error] == true;

  void markLogged(Object error) {
    if (!_isPrimitive(error)) _loggedErrors[error] = true;
  }

  void debug(
    String tag,
    String message, {
    String? sourceId,
    Map<String, Object?>? fields,
  }) {
    if (!_verbose || _closed) return;
    _write(LogLevel.debug, tag, message, sourceId: sourceId, fields: fields);
  }

  void info(
    String tag,
    String message, {
    String? sourceId,
    Map<String, Object?>? fields,
  }) {
    if (_closed) return;
    _write(LogLevel.info, tag, message, sourceId: sourceId, fields: fields);
  }

  void warning(
    String tag,
    String message, {
    String? sourceId,
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stack,
  }) {
    if (_closed) return;
    _write(
      LogLevel.warning,
      tag,
      message,
      sourceId: sourceId,
      fields: fields,
      error: error,
      stack: stack,
    );
  }

  void error(
    String tag,
    String message, {
    String? sourceId,
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stack,
    bool deduplicate = true,
  }) {
    if (_closed) return;
    if (deduplicate && error != null && isLogged(error)) return;
    if (error != null && !isCancelled(error)) {
      markLogged(error);
    }
    _write(
      LogLevel.error,
      tag,
      message,
      sourceId: sourceId,
      fields: fields,
      error: error,
      stack: stack,
    );
  }

  void _write(
    LogLevel level,
    String tag,
    String message, {
    String? sourceId,
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stack,
  }) {
    if (_closed) return;
    var effectiveLevel = level;
    var effectiveStack = stack;
    if (error != null && isCancelled(error)) {
      if (!_verbose) return;
      effectiveLevel = LogLevel.debug;
      effectiveStack = null;
    }
    if (effectiveLevel == LogLevel.debug && !_verbose) return;

    try {
      final now = DateTime.now();
      final id = '$sessionId-${++_records}';
      final cleanMessage = LogValue.truncate(
        LogRedaction.redactText(message),
        LogValue.maxTextChars,
      );
      final cleanFields = _cleanFields(fields);
      final cleanError = error == null ? null : _formatError(error);
      final cleanStack = _formatStack(error, effectiveStack);

      var recordMap = <String, Object?>{
        'id': id,
        'time': now.toUtc().toIso8601String(),
        'level': effectiveLevel.name,
        'tag': tag,
        'message': cleanMessage,
        'source': ?(sourceId != null && sourceId.isNotEmpty ? sourceId : null),
        'fields': ?(cleanFields != null && cleanFields.isNotEmpty
            ? cleanFields
            : null),
        'error': ?cleanError,
        'stack': ?cleanStack,
      };

      var line = '${jsonEncode(recordMap)}\n';
      var bytes = utf8.encode(line).length;
      if (bytes > maxRecordBytes) {
        recordMap = <String, Object?>{
          'id': id,
          'time': now.toUtc().toIso8601String(),
          'level': effectiveLevel.name,
          'tag': tag,
          'message': LogValue.truncate(cleanMessage, 1024),
          if (sourceId != null && sourceId.isNotEmpty) 'source': sourceId,
          if (cleanFields != null && cleanFields.isNotEmpty)
            'fields': {'_omitted': 'Record exceeded 64 KiB'},
          if (cleanError != null) 'error': LogValue.truncate(cleanError, 2048),
          if (cleanStack != null) 'stack': LogValue.truncate(cleanStack, 4096),
        };
        line = '${jsonEncode(recordMap)}\n';
        bytes = utf8.encode(line).length;
      }

      final item = (line: line, time: now, bytes: bytes);
      _recent.add(item);
      _recentBytes += bytes;
      while (_recent.length > _maxRecent || _recentBytes > _maxMemoryBytes) {
        final removed = _recent.removeFirst();
        _recentBytes -= removed.bytes;
      }
      _revision++;
      _changed();

      if (console) {
        final entry = LogEntry(
          id: id,
          time: now,
          level: effectiveLevel,
          tag: tag,
          message: cleanMessage,
          sourceId: sourceId,
          fields: (recordMap['fields'] as Map<String, Object?>?) ?? const {},
          error: recordMap['error'] as String?,
          stack: recordMap['stack'] as String?,
        );
        developer.log(
          LogValue.truncate(entry.text, 4096),
          name: 'oho.$tag',
          level: switch (effectiveLevel) {
            LogLevel.debug => 500,
            LogLevel.info => 800,
            LogLevel.warning => 900,
            LogLevel.error => 1000,
          },
        );
      }
      _enqueue(item);
    } catch (_) {
      // Logging must never throw or mask caller exceptions.
    }
  }

  static Map<String, Object?>? _cleanFields(Map<String, Object?>? raw) {
    if (raw == null || raw.isEmpty) return null;
    final redacted = LogRedaction.redactValue(raw);
    final sanitized = LogValue.sanitize(redacted);
    if (sanitized is! Map) return null;
    final result = <String, Object?>{};
    for (final entry in sanitized.entries) {
      final value = entry.value;
      if (value == null) continue;
      if (value is Map && value.isEmpty) continue;
      if (value is List && value.isEmpty) continue;
      result['${entry.key}'] = value;
    }
    return result.isEmpty ? null : result;
  }

  static String _formatError(Object error) {
    final text = switch (error) {
      SourceException() => 'SourceException(${error.code}): ${error.message}',
      FormatException() => 'FormatException: ${error.message}',
      FileSystemException() =>
        'FileSystemException: ${error.message}'
            '${error.osError != null ? ' (osError: ${error.osError!.errorCode})' : ''}',
      _ => error.toString(),
    };
    return LogValue.truncate(
      LogRedaction.redactText(text),
      LogValue.maxTextChars,
    );
  }

  static String? _formatStack(Object? error, StackTrace? stack) {
    final jsStack = error is SourceException ? error.stack?.trimRight() : null;
    final dartStack = stack?.toString().trimRight();
    final parts = [
      if (jsStack != null && jsStack.isNotEmpty) jsStack,
      if (dartStack != null && dartStack.isNotEmpty) dartStack,
    ];
    if (parts.isEmpty) return null;
    return LogValue.truncate(
      LogRedaction.redactText(parts.join('\n')),
      LogValue.maxStackChars,
    );
  }

  void _changed() {
    if (_notification != null || _closed) return;
    _notification = Timer(Duration.zero, () {
      _notification = null;
      if (!_closed) notifyListeners();
    });
  }

  void _enqueue(_Record item) {
    while (_pending.length >= _maxQueue ||
        _pendingBytes + _writingBytes + item.bytes > _maxMemoryBytes) {
      if (_pending.isEmpty) return;
      final low = _pending
          .where(
            (r) =>
                !r.line.contains('"level":"error"') &&
                !r.line.contains('"level":"warning"'),
          )
          .firstOrNull;
      final removed = low ?? _pending.first;
      _pending.remove(removed);
      _pendingBytes -= removed.bytes;
    }
    _pending.add(item);
    _pendingBytes += item.bytes;
    _scheduleDrain();
  }

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _io.then((_) => action());
    _io = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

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
          await _migrateFromLegacy();
          _storageAvailable = true;
          await _prune();
          await _drain();
        } catch (_) {
          _storageAvailable = false;
          _active = null;
          _changed();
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

  Future<void> _migrateFromLegacy() async {
    final marker = File(p.join(_directory!.path, '.log-v4'));
    if (await marker.exists()) return;
    await for (final entity in _directory!.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (_legacyFileName.hasMatch(name) ||
          name.startsWith('.selected-evidence')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
    await _cleanTemporaryExports(all: true);
    await marker.writeAsString('4', flush: true);
  }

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
    final cutoff = DateTime.now().subtract(retention).millisecondsSinceEpoch;
    for (final file in files.toList()) {
      final created =
          int.tryParse(_fileName.firstMatch(p.basename(file.path))![1]!) ?? 0;
      if (created >= cutoff) continue;
      await file.delete();
      files.remove(file);
      if (_active?.path == file.path) _active = null;
    }
    while (files.length > maxFiles) {
      final file = files.firstWhere((f) => f.path != _active?.path);
      await file.delete();
      files.remove(file);
    }
  }

  Future<void> _drain() async {
    final cutoff = DateTime.now().subtract(retention);
    _recent.removeWhere((r) => r.time.isBefore(cutoff));
    _recentBytes = _recent.fold(0, (sum, r) => sum + r.bytes);
    _pending.removeWhere((r) => r.time.isBefore(cutoff));
    _pendingBytes = _pending.fold(0, (sum, r) => sum + r.bytes);
    if (!_storageAvailable) return;
    try {
      var budget = _pending.length;
      while (_pending.isNotEmpty && budget-- > 0) {
        final item = _pending.removeFirst();
        _pendingBytes -= item.bytes;
        final batch = <_Record>[item];
        _writing = batch;
        _writingBytes = item.bytes;
        if (_active == null || _activeBytes + item.bytes > maxFileBytes) {
          _active = File(
            p.join(
              _directory!.path,
              'oho-v4-${DateTime.now().millisecondsSinceEpoch}-$sessionId-${++_sequence}.jsonl',
            ),
          );
          _activeBytes = 0;
          await _active!.writeAsString('');
          await _prune();
        }
        while (_pending.isNotEmpty &&
            budget > 0 &&
            _writingBytes + _pending.first.bytes <= 60 * 1024 &&
            _activeBytes + _writingBytes + _pending.first.bytes <=
                maxFileBytes) {
          final next = _pending.removeFirst();
          _pendingBytes -= next.bytes;
          batch.add(next);
          _writingBytes += next.bytes;
          budget--;
        }
        await _active!.writeAsString(
          batch.map((r) => r.line).join(),
          mode: FileMode.append,
          flush: true,
        );
        _activeBytes += _writingBytes;
        _writing = null;
        _writingBytes = 0;
      }
    } catch (_) {
      final interrupted = _writing;
      _writing = null;
      if (interrupted != null) {
        for (final item in interrupted.reversed) {
          _pending.addFirst(item);
          _pendingBytes += item.bytes;
        }
      }
      _writingBytes = 0;
      _storageAvailable = false;
      _active = null;
      _changed();
    }
  }

  Future<void> flush() => _exclusive(() async {
    await _drain();
    if (_storageAvailable) {
      try {
        await _prune();
        await _drain();
      } catch (_) {
        _storageAvailable = false;
        _active = null;
      }
    }
  });

  Future<void> clear() => _exclusive(() async {
    _clearEpoch++;
    _revision++;
    _pending.clear();
    _recent.clear();
    _pendingBytes = _recentBytes = 0;
    _active = null;
    _activeBytes = 0;
    for (final file in await _files()) {
      await file.delete();
    }
    if (_directory != null) _storageAvailable = true;
    await _cleanTemporaryExports(all: true);
    if (!_closed) notifyListeners();
  });

  Future<({int epoch, List<String> lines, bool storageAvailable})> snapshot() =>
      _exclusive(() async {
        await _drain();
        final lines = <String>{};
        var readable = _storageAvailable;
        try {
          await _prune();
          for (final file in await _files()) {
            try {
              lines.addAll(
                const LineSplitter().convert(
                  await file.readAsString(
                    encoding: const Utf8Codec(allowMalformed: true),
                  ),
                ),
              );
            } catch (_) {
              readable = false;
            }
          }
        } catch (_) {
          readable = false;
        }
        lines.addAll(_pending.map((r) => r.line.trimRight()));
        lines.addAll(_recent.map((r) => r.line.trimRight()));
        return (
          epoch: _clearEpoch,
          lines: List<String>.unmodifiable(lines),
          storageAvailable: readable,
        );
      });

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

  static Future<bool> _cleanTemporaryExports({bool all = false}) async {
    try {
      final directory = Directory(
        p.join((await getTemporaryDirectory()).path, 'oho_diagnostics'),
      );
      if (await directory.exists()) {
        await _cleanExports(directory, all: all, expiredOnly: !all);
      }
      return true;
    } catch (_) {
      return false;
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
          !expiredOnly && i < files.length - 1 ||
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
    await flush();
    await _exclusive(_drain);
    _closed = true;
    _notification?.cancel();
    _notification = null;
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
