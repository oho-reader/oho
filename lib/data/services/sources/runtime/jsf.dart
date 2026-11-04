import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:jsf/jsf.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/runtime/bootstrap.dart';
import 'package:oho/data/services/sources/runtime/call_budget.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

/// One worker/runtime per loaded source. This is the only jsf-dependent file.
class JsfSourceRuntime implements SourceRuntime {
  JsfSourceRuntime._(this._host, this._timeout);
  final SourceHostCall _host;
  final Duration _timeout;
  final _messages = ReceivePort();
  final _exits = ReceivePort();
  final _ready = Completer<void>();
  final _terminated = Completer<void>();
  Future<void>? _shutdownFuture;
  final _pending = <int, Completer<Object?>>{};
  final _budgets = <int, SourceCallBudget>{};
  int _interactions = 0;
  Isolate? _worker;
  SendPort? _send;
  int _nextId = 0;
  bool _closed = false;
  @override
  Map<String, Object?> description = const {};

  static Future<SourceRuntime> start(
    String script,
    SourceHostCall host, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final runtime = JsfSourceRuntime._(host, timeout);
    runtime._messages.listen(runtime._receive);
    runtime._exits.listen((_) {
      if (!runtime._terminated.isCompleted) runtime._terminated.complete();
      runtime._fail(
        const SourceException('runtimeClosed', 'Plugin worker exited'),
      );
    });
    try {
      runtime._worker = await Isolate.spawn(
        _sourceWorker,
        (runtime._messages.sendPort, script),
        onExit: runtime._exits.sendPort,
        onError: runtime._messages.sendPort,
      );
      await runtime._ready.future.timeout(timeout);
      return runtime;
    } catch (error) {
      await runtime.close();
      if (error is SourceException) rethrow;
      throw SourceException('loadFailed', '$error');
    }
  }

  void _receive(dynamic message) {
    if (message is Map && message['type'] == 'closed') {
      if (!_terminated.isCompleted) _terminated.complete();
      return;
    }
    if (_closed) return;
    if (message is! Map) {
      _fail(SourceException('scriptError', '$message'));
      return;
    }
    switch (message['type']) {
      case 'ready':
        _send = message['port'] as SendPort;
        description = sourceObject(message['description'], 'description');
        if (!_ready.isCompleted) _ready.complete();
      case 'host':
        unawaited(_hostMessage(message));
      case 'result':
        final pending = _pending.remove(message['id']);
        if (pending == null) return;
        if (message['ok'] == true) {
          pending.complete(message['value']);
        } else {
          pending.completeError(
            SourceException.fromJson(sourceObject(message['error'], 'error')),
          );
        }
      case 'fatal':
        _fail(
          SourceException.fromJson(sourceObject(message['error'], 'error')),
        );
    }
  }

  Future<void> _hostMessage(Map<dynamic, dynamic> message) async {
    Object? value;
    Map<String, Object?>? error;
    final interactive = message['method'] == 'webview.open';
    if (interactive && _interactions++ == 0) {
      for (final budget in _budgets.values) {
        budget.pause();
      }
    }
    try {
      value = await _host(
        message['method'] as String,
        sourceObject(message['args'], 'host arguments'),
      );
    } catch (failure) {
      error = failure is SourceException
          ? failure.toJson()
          : SourceException('hostError', '$failure').toJson();
    } finally {
      if (interactive && --_interactions == 0) {
        for (final budget in _budgets.values) {
          budget.resume();
        }
      }
    }
    if (!_closed) {
      _send?.send({
        'type': 'hostResult',
        'id': message['id'],
        'ok': error == null,
        'value': value,
        'error': error,
      });
    }
  }

  void _fail(SourceException error) {
    if (_closed) return;
    if (!_ready.isCompleted) _ready.completeError(error);
    for (final pending in _pending.values) {
      pending.completeError(error);
    }
    _pending.clear();
    for (final budget in _budgets.values) {
      budget.dispose();
    }
    _budgets.clear();
    _closed = true;
    _shutdownFuture ??= _shutdown();
  }

  Future<void> _shutdown() async {
    if (_send != null) {
      _send!.send({'type': 'close'});
      try {
        await _terminated.future.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        /* A stuck native call needs a last-resort kill. */
      }
    }
    _worker?.kill(priority: Isolate.immediate);
    _messages.close();
    _exits.close();
  }

  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async {
    if (_closed) {
      throw const SourceException('runtimeClosed', 'Plugin runtime is closed');
    }
    if (!sourceMethods.contains(method)) {
      throw const SourceException('unsupported', 'Unknown plugin method');
    }
    if (_pending.length >= 32) {
      throw const SourceException('busy', 'Too many pending plugin calls');
    }
    final id = ++_nextId;
    final result = Completer<Object?>();
    _pending[id] = result;
    _send!.send({'type': 'invoke', 'id': id, 'method': method, 'args': args});
    _budgets[id] = SourceCallBudget(_timeout, () {
      _fail(
        const SourceException(
          'timeout',
          'Plugin call timed out; runtime terminated',
        ),
      );
    }, paused: _interactions > 0);
    try {
      return await result.future;
    } finally {
      _budgets.remove(id)?.dispose();
    }
  }

  @override
  Future<void> close() async {
    _fail(const SourceException('cancelled', 'Plugin runtime closed'));
    await _shutdownFuture;
  }
}

Object? _engineValue(Object? value) {
  if (value is Uint8List) return JsTypedArray('Uint8Array', value.toList());
  if (value is List) return value.map(_engineValue).toList();
  if (value is Map) {
    return value.map((key, value) => MapEntry(key, _engineValue(value)));
  }
  return value;
}

Object? _portable(Object? value) {
  if (value is JsTypedArray && value.name == 'Uint8Array') {
    return Uint8List.fromList(value.values.cast<int>());
  }
  if (value == null || value is String || value is bool || value is Uint8List) {
    return value;
  }
  if (value is num && value.isFinite) return value;
  if (value is List) return value.map(_portable).toList();
  if (value is Map && value.keys.every((key) => key is String)) {
    return value.map((key, value) => MapEntry(key as String, _portable(value)));
  }
  throw const SourceException(
    'invalidData',
    'Only JSON values and Uint8Array may cross the plugin boundary',
  );
}

Future<void> _sourceWorker((SendPort, String) arguments) async {
  final (parent, script) = arguments;
  final inbox = ReceivePort();
  final hostCalls = <int, Completer<Object?>>{};
  var nextHostId = 0;
  JsRuntime? runtime;
  try {
    runtime = JsRuntime(
      options: const JsRuntimeOptions(
        memoryLimitBytes: 64 * 1024 * 1024,
        maxStackSizeBytes: 1024 * 1024,
        timeout: Duration(seconds: 2),
        maxTimers: 64,
        maxPendingFutures: 128,
      ),
    );
    runtime.registerFunction('__ohoHost', (args) {
      if (hostCalls.length >= 128) {
        throw const SourceException('busy', 'Too many host calls');
      }
      final id = ++nextHostId;
      final result = Completer<Object?>();
      hostCalls[id] = result;
      parent.send({
        'type': 'host',
        'id': id,
        'method': args[0],
        'args': _portable(args[1]),
      });
      return result.future;
    });
    runtime.eval(sourceBootstrap, filename: 'oho-api-v1.js');
    runtime.eval(script, filename: 'source.js');
    final description = _portable(runtime.eval('__ohoLoad()'));
    final invoke = runtime.evalValue('__ohoInvoke');
    parent.send({
      'type': 'ready',
      'port': inbox.sendPort,
      'description': description,
    });
    final engine = runtime;
    inbox.listen((dynamic message) {
      if (message['type'] == 'close') {
        invoke.dispose();
        engine.dispose();
        inbox.close();
        Isolate.exit(parent, {'type': 'closed'});
      } else if (message['type'] == 'hostResult') {
        // Pass a structured envelope, not an engine-specific exception.
        hostCalls.remove(message['id'])?.complete({
          'ok': message['ok'],
          'value': _engineValue(message['value']),
          'error': message['error'],
        });
      } else if (message['type'] == 'invoke') {
        unawaited(() async {
          try {
            final promise = engine.callValue(invoke, [
              message['method'],
              _engineValue(message['args']),
            ]);
            Object? result;
            try {
              result = await engine.awaitValue(promise);
            } finally {
              promise.dispose();
            }
            final envelope = sourceObject(_portable(result), 'plugin result');
            parent.send({'type': 'result', 'id': message['id'], ...envelope});
          } catch (error, stack) {
            parent.send({
              'type': 'result',
              'id': message['id'],
              'ok': false,
              'error':
                  (error is SourceException
                          ? error
                          : SourceException(
                              'scriptError',
                              '$error',
                              stack: '$stack',
                            ))
                      .toJson(),
            });
          }
        }());
      }
    });
  } catch (error, stack) {
    parent.send({
      'type': 'fatal',
      'error': SourceException(
        'loadFailed',
        '$error',
        stack: '$stack',
      ).toJson(),
    });
    inbox.close();
    runtime?.dispose();
  }
}
