import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/data/services/logging/log_value.dart';
import 'package:oho/data/services/logging/redaction.dart';

export 'package:oho/domain/diagnostics.dart' show LogLevel;

/// Business outcomes are durable; routine work is retained only as bounded
/// context. Attempts defer even failures until their owning operation fails.
enum LogPolicy {
  operation,
  diagnostic,

  /// The owning operation must record its final outcome. Without an owner,
  /// [run] falls back to diagnostic policy so standalone failures are not lost.
  attempt,
}

typedef _Record = ({
  String id,
  String line,
  LogLevel level,
  DateTime time,
  int bytes,
  String? operation,
  List<String> links,
  bool contextual,
});

/// Causal local diagnostic evidence with bounded storage and memory fallback.
class AppLog extends ChangeNotifier {
  AppLog({this.debugBuild = kDebugMode, this.console = kDebugMode});

  static const maxFileBytes = 20 * 1024 * 1024;
  static const maxFiles = 10;
  static const retention = Duration(days: 7);
  static const _maxQueue = 256;
  static const _maxRecordBytes = 16 * 1024 * 1024;
  static const _maxMemoryBytes = 16 * 1024 * 1024;
  static final _operationKey = Object();
  static final _sessionKey = Object();
  static final _policyKey = Object();
  static Map<String, String>? get currentIdentity {
    final operation = Zone.current[_operationKey] as String?;
    final session = Zone.current[_sessionKey] as String?;
    return operation == null || session == null
        ? null
        : {'operation': operation, 'session': session};
  }

  static final _contextKey = Object();
  static final _fileName = RegExp(r'^oho-(\d+)-[a-f0-9]+-\d+\.jsonl$');
  static final _identifier = RegExp(r'^[a-z][a-zA-Z0-9_.]{0,79}$');

  final bool debugBuild;
  final bool console;
  final _redaction = LogRedaction();

  /// Mark a declared credential and remove its value from diagnostic evidence.
  String secret(Object? value) => _redaction.secret(value);
  late final String sessionId = _randomHex();
  final _failures = Expando<String>('diagnostic operation');
  final _pending = Queue<_Record>();
  final _recent = Queue<_Record>();
  final _promoted = <String>{};
  int _contextEvictedThrough = 0;
  LogPolicy get _policy =>
      Zone.current[_policyKey] as LogPolicy? ?? LogPolicy.operation;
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
  int _operations = 0;
  int _records = 0;
  int _revision = 0;
  int _clearEpoch = 0;
  int _dropped = 0;
  bool _scheduled = false;
  bool _storageAvailable = false;
  bool _closed = false;

  int get revision => _revision;
  bool get storageAvailable => _storageAvailable;
  String newOperation() => 'op-${++_operations}';
  String? get currentOperation => Zone.current[_operationKey] as String?;
  Map<String, Object?> get context =>
      Zone.current[_contextKey] as Map<String, Object?>? ?? const {};

  /// Original identifiers, not session-local pseudonyms.
  String reference(String value) => value;

  String? operationFor(Object error) {
    if (error is String || error is num || error is bool) return null;
    return _failures[error] ??
        (error is SourceException ? error.diagnosticOperation : null);
  }

  T inOperation<T>(String id, T Function() action, {LogPolicy? policy}) =>
      runZoned(
        action,
        zoneValues: {
          _operationKey: id,
          _sessionKey: sessionId,
          _policyKey: _policy == LogPolicy.attempt
              ? _policy
              : policy ?? _policy,
        },
      );
  T withContext<T>(Map<String, Object?> fields, T Function() action) =>
      runZoned(
        action,
        zoneValues: {
          _contextKey: {...context, ...fields},
        },
      );

  /// Record a business action and all nested work under explicit causal IDs.
  Future<T> run<T>(
    String scope,
    String action,
    Future<T> Function() work, {
    Map<String, Object?> fields = const {},
    String? sourceId,
    String? sourceName,
    Map<String, Object?> Function(T value)? resultFields,
    bool Function(Object error)? isCancellation,
    LogPolicy policy = LogPolicy.operation,
  }) {
    final operation = newOperation();
    final parent = currentOperation;
    final watch = Stopwatch()..start();
    final effectivePolicy = _policy == LogPolicy.attempt
        ? LogPolicy.attempt
        : policy == LogPolicy.operation
        ? _policy
        : policy == LogPolicy.attempt && parent == null
        ? LogPolicy.diagnostic
        : policy;
    return runZoned(
      () => withContext(
        fields,
        () => inOperation(operation, () async {
          record(
            LogLevel.info,
            scope,
            '${action}_started',
            parent: parent,
            sourceId: sourceId,
            sourceName: sourceName,
          );
          try {
            final value = await work();
            Map<String, Object?> result = const {};
            try {
              result = resultFields?.call(value) ?? const {};
            } catch (error, stack) {
              record(
                LogLevel.warning,
                'logging',
                'result_description_failed',
                error: error,
                stack: stack,
              );
            }
            final state = result['state'];
            final outcome = state == 'cancelled' || state == 'superseded'
                ? state
                : 'completed';
            record(
              outcome != 'completed'
                  ? LogLevel.trace
                  : state == 'partial'
                  ? LogLevel.warning
                  : LogLevel.info,
              scope,
              '${action}_$outcome',
              parent: parent,
              sourceId: sourceId,
              sourceName: sourceName,
              fields: {'durationMs': watch.elapsedMilliseconds, ...result},
            );
            return value;
          } catch (error, stack) {
            final cancelled = isCancellation?.call(error) ?? _cancelled(error);
            record(
              cancelled ? LogLevel.trace : LogLevel.error,
              scope,
              '${action}_${cancelled ? 'cancelled' : 'failed'}',
              parent: parent,
              sourceId: sourceId,
              sourceName: sourceName,
              fields: {'durationMs': watch.elapsedMilliseconds},
              error: error,
              stack: stack,
            );
            rethrow;
          }
        }),
      ),
      zoneValues: {_policyKey: effectivePolicy},
    );
  }

  static bool _cancelled(Object error) =>
      error is SourceException &&
      {'cancelled', 'runtimeClosed'}.contains(error.code);

  void failure(
    String scope,
    String title,
    Object error,
    StackTrace stack, {
    String? sourceId,
    String? sourceName,
    Map<String, Object?> fields = const {},
  }) {
    record(
      _cancelled(error) ? LogLevel.trace : LogLevel.error,
      scope,
      _cancelled(error) ? 'operation_cancelled' : 'operation_failed',
      policy: _cancelled(error) ? LogPolicy.diagnostic : null,
      title: _cancelled(error)
          ? title.replaceFirst(RegExp(r'failed$'), 'cancelled')
          : title,
      error: error,
      stack: stack,
      sourceId: sourceId,
      sourceName: sourceName,
      fields: fields,
    );
  }

  void _changed() {
    if (_notification != null || _closed) return;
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
    LogPolicy? policy,
  }) {
    if (_closed || level == LogLevel.debug && !debugBuild) return;
    try {
      if (!_identifier.hasMatch(scope) || !_identifier.hasMatch(event)) return;
      final trackable =
          error != null && error is! String && error is! num && error is! bool;
      final previous = trackable ? _failures[error] : null;
      final cause =
          previous ??
          (error is SourceException ? error.diagnosticOperation : null);
      final effective =
          operation ??
          currentOperation ??
          previous ??
          cause ??
          (error == null ? null : newOperation());
      if (trackable && effective != null) _failures[error] = effective;
      final effectivePolicy = _policy == LogPolicy.attempt
          ? LogPolicy.attempt
          : policy ?? _policy;
      final problem = level.index >= LogLevel.warning.index;
      final contextual =
          effectivePolicy == LogPolicy.attempt ||
          effectivePolicy == LogPolicy.diagnostic && !problem;
      final recordedLevel = contextual ? LogLevel.trace : level;
      final raw = <String, Object?>{
        'schema': 3,
        'time': DateTime.now().toUtc().toIso8601String(),
        'level': recordedLevel.name,
        'scope': scope,
        'event': event,
        'id': '$sessionId-${++_records}',
        'operation': ?effective,
        'parent': ?parent,
        if (cause != null && cause != effective) 'causeOperation': cause,
        'reference': ?reference,
        'sourceId': ?sourceId,
        'sourceName': ?sourceName,
        'message': ?message,
        'title': ?title,
        'fields': {
          ...context,
          ...fields,
          if (contextual && problem) 'attemptLevel': level.name,
          if (problem &&
              !contextual &&
              <String>[?effective, ?parent, ?cause].any((id) {
                final sequence = _operationSequence(id);
                return sequence > 0 && sequence <= _contextEvictedThrough;
              }))
            'contextMayBeIncomplete': true,
        },
        if (error != null)
          'error': error is FormatException
              ? 'FormatException: ${error.message}'
              : error.toString(),
        if (error != null) 'errorType': error.runtimeType.toString(),
        if (error is SourceException) 'errorCode': error.code,
        if (error is SourceException && error.stack != null)
          'sourceStack': error.stack,
        if (error is FileSystemException && error.osError != null)
          'osErrorCode': error.osError!.errorCode,
        if (error is FormatException) ...{
          // Parsing input may be a decrypted backup or an authentication body.
          'errorSource': error.source == null
              ? null
              : '[Parsing input omitted]',
          'errorOffset': error.offset,
        },
        if (stack != null) 'stack': stack.toString(),
      };
      final filtered = _redaction.capture(raw);
      final data = _redaction.exhausted
          ? <String, Object?>{
              for (final key in [
                'schema',
                'time',
                'level',
                'scope',
                'event',
                'id',
                'operation',
                'parent',
                'causeOperation',
                'errorType',
              ])
                if (raw.containsKey(key)) key: raw[key],
              'fields': {
                'omitted': 'Credential filter capacity exceeded; payloads disabled for this session',
              },
              'truncated': true,
            }
          : Map<String, Object?>.from(LogValue.capture(filtered)! as Map);
      // This generated correlation ID is not an authentication session cookie.
      data['session'] = sessionId;
      if (LogValue.incomplete(data['fields']) ||
          LogValue.incomplete(data['message'])) {
        data['truncated'] = true;
      }
      var line = '${jsonEncode(data)}\n';
      if (utf8.encode(line).length > _maxRecordBytes) {
        // A pathological collection or stack must not discard the whole failure.
        final originalBytes = utf8.encode(line).length;
        data['fields'] = {
          'omitted': 'Record exceeds 16 MiB',
          'originalBytes': originalBytes,
        };
        for (final key in [
          'message',
          'error',
          'stack',
          'sourceStack',
          'errorSource',
          'title',
        ]) {
          final value = data[key];
          if (value is String) {
            data[key] = LogValue.text(value, maxBytes: 256 * 1024);
          } else if (value != null) {
            data[key] = LogValue.text(jsonEncode(value), maxBytes: 256 * 1024);
          }
        }
        data['truncated'] = true;
        line = '${jsonEncode(data)}\n';
      }
      final item = (
        id: raw['id'] as String,
        line: line,
        level: recordedLevel,
        time: DateTime.now(),
        bytes: utf8.encode(line).length,
        operation: effective,
        links: <String>[
          ?parent,
          ?cause,
          if (fields['relatedSession'] == sessionId &&
              fields['relatedOperation'] is String)
            fields['relatedOperation'] as String,
        ],
        contextual: contextual,
      );
      if (problem && !contextual) _retainContext(item);
      _recent.add(item);
      _recentBytes += item.bytes;
      while (_recent.length > 128 || _recentBytes > _maxMemoryBytes) {
        final removed = _recent.removeFirst();
        _recentBytes -= removed.bytes;
        _promoted.remove(removed.id);
        if (removed.contextual) {
          // New, unrelated operations cannot have lost earlier evidence. Older
          // operations may have, without keeping unbounded per-operation state.
          _contextEvictedThrough = max(
            _contextEvictedThrough,
            _operationSequence(removed.operation),
          );
        }
      }
      _revision++;
      _changed();
      if (console && recordedLevel != LogLevel.trace) {
        // Avoid flooding the IDE with routine work or megabyte bodies.
        developer.log(
          line.length <= 8192
              ? line.trimRight()
              : '${line.substring(0, 8192)}\n[Console preview truncated; full event retained in local diagnostics]',
          name: 'oho.$scope',
          level: switch (recordedLevel) {
            LogLevel.trace => 300,
            LogLevel.debug => 500,
            LogLevel.info => 800,
            LogLevel.warning => 900,
            LogLevel.error => 1000,
          },
        );
      }
      if (!contextual) _enqueue(item);
    } catch (_) {
      // Logging must not replace the original exception.
      _dropped++;
    }
  }

  static int _operationSequence(String? operation) =>
      operation != null && operation.startsWith('op-')
      ? int.tryParse(operation.substring(3)) ?? 0
      : 0;

  void _retainContext(_Record failure) {
    final operations = <String>{?failure.operation, ...failure.links};
    if (operations.isEmpty) return;
    // Follow explicit causal links only, including successful shared work.
    var changed = true;
    while (changed) {
      changed = false;
      for (final record in _recent) {
        if (operations.contains(record.operation) ||
            record.links.any(operations.contains)) {
          for (final operation in <String>[
            ?record.operation,
            ...record.links,
          ]) {
            if (operations.add(operation)) changed = true;
          }
        }
      }
    }
    for (final record in _recent) {
      if (record.contextual &&
          operations.contains(record.operation) &&
          !_promoted.contains(record.id) &&
          _enqueue(record)) {
        _promoted.add(record.id);
      }
    }
  }

  bool _enqueue(_Record item) {
    while (_pending.length >= _maxQueue ||
        _pendingBytes + _writingBytes + item.bytes > _maxMemoryBytes) {
      if (item.level.index < LogLevel.warning.index || _pending.isEmpty) {
        _dropped++;
        return false;
      }
      final low = _pending
          .where((r) => r.level.index < LogLevel.warning.index)
          .firstOrNull;
      final removed = low ?? _pending.first;
      _pending.remove(removed);
      _pendingBytes -= removed.bytes;
      _dropped++;
    }
    _pending.add(item);
    _pendingBytes += item.bytes;
    _scheduleDrain();
    return true;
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
          await _removeLegacyLogs();
          _storageAvailable = true;
          await _prune();
          await _drain();
        } catch (error, stack) {
          _storageFailure(error, stack);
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

  void _storageFailure(Object error, StackTrace stack) {
    _storageAvailable = false;
    _active = null;
    record(
      LogLevel.error,
      'logging',
      'storage_failed',
      error: error,
      stack: stack,
    );
    _changed();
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

  Future<void> _removeLegacyLogs() async {
    final marker = File(p.join(_directory!.path, '.selected-evidence-v3'));
    if (!await marker.exists()) {
      final files = await _files();
      for (final file in files) {
        await file.delete();
      }
      await marker.writeAsString('3', flush: true);
      if (files.isNotEmpty) {
        record(
          LogLevel.warning,
          'logging',
          'legacy_credentials_removed',
          title: 'Old diagnostic logs removed because they may contain credentials',
          fields: {'files': files.length},
        );
      }
    }
    // Retry temporary-export cleanup independently if platform storage fails.
    final exportsMarker = File(
      p.join(_directory!.path, '.selected-evidence-exports-v3'),
    );
    if (!await exportsMarker.exists() &&
        await _cleanTemporaryExports(all: true)) {
      await exportsMarker.writeAsString('3', flush: true);
    }
  }

  Future<void> _prune() async {
    final files = await _files();
    final cutoff = DateTime.now().subtract(retention).millisecondsSinceEpoch;
    var expired = 0;
    var trimmed = 0;
    for (final file in files.toList()) {
      final created =
          int.tryParse(_fileName.firstMatch(p.basename(file.path))![1]!) ?? 0;
      if (created >= cutoff) continue;
      await file.delete();
      files.remove(file);
      if (_active?.path == file.path) _active = null;
      expired++;
    }
    while (files.length > maxFiles) {
      final file = files.firstWhere((file) => file.path != _active?.path);
      await file.delete();
      files.remove(file);
      trimmed++;
    }
    if (expired + trimmed > 0) {
      record(
        LogLevel.warning,
        'logging',
        'history_trimmed',
        title: trimmed > 0
            ? 'Older diagnostic history removed at the storage limit'
            : 'Expired diagnostic history removed after 7 days',
        fields: {'expiredFiles': expired, 'capacityFiles': trimmed},
      );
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
      // Reserve room for the loss report without hiding losses from memory-only snapshots.
      final dropped = _dropped;
      if (dropped > 0 &&
          _pending.length < _maxQueue &&
          _pendingBytes < _maxMemoryBytes ~/ 2) {
        _dropped = 0;
        record(
          LogLevel.warning,
          'logging',
          'records_dropped',
          fields: {'dropped': dropped},
        );
      }
      var budget = _pending.length;
      while (_pending.isNotEmpty && budget-- > 0) {
        // Detach before awaiting disk I/O: concurrent producers may evict queued
        // records, but must never evict the record currently being written.
        final item = _pending.removeFirst();
        _pendingBytes -= item.bytes;
        final batch = <_Record>[item];
        _writing = batch;
        _writingBytes = item.bytes;
        if (_active == null || _activeBytes + item.bytes > maxFileBytes) {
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
        // Batch small records without crossing the file or drain budget.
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
    } catch (error, stack) {
      final interrupted = _writing;
      _writing = null;
      if (interrupted != null) {
        for (final item in interrupted.reversed) {
          _pending.addFirst(item);
          _pendingBytes += item.bytes;
        }
      }
      _writingBytes = 0;
      _storageFailure(error, stack);
    }
  }

  Future<void> flush() => _exclusive(() async {
    await _drain();
    if (_storageAvailable) {
      try {
        await _prune();
        await _drain();
      } catch (error, stack) {
        _storageFailure(error, stack);
      }
    }
  });

  Future<void> clear() => _exclusive(() async {
    _clearEpoch++;
    _revision++;
    _pending.clear();
    _recent.clear();
    _promoted.clear();
    _contextEvictedThrough = 0;
    _pendingBytes = _recentBytes = _dropped = 0;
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
            } catch (error, stack) {
              readable = false;
              record(
                LogLevel.warning,
                'logging',
                'history_read_failed',
                fields: {'path': file.path},
                error: error,
                stack: stack,
              );
            }
          }
        } catch (error, stack) {
          readable = false;
          record(
            LogLevel.warning,
            'logging',
            'history_read_failed',
            error: error,
            stack: stack,
          );
        }
        lines.addAll(_pending.map((r) => r.line.trimRight()));
        lines.addAll(_recent.map((r) => r.line.trimRight()));
        if (_dropped > 0) {
          lines.add(
            jsonEncode({
              'id': '$sessionId-loss-$_records',
              'session': sessionId,
              'time': DateTime.now().toUtc().toIso8601String(),
              'level': 'warning',
              'scope': 'logging',
              'event': 'records_dropped',
              'fields': {'dropped': _dropped},
            }),
          );
        }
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
      // Export cleanup is independent of application resources.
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
    record(LogLevel.info, 'app', 'logging_stopped');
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
