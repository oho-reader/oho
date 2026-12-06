import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:jsf/jsf.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/runtime/bootstrap.dart';
import 'package:oho/data/services/sources/runtime/call_budget.dart';
import 'package:oho/data/services/sources/runtime/html_query.dart';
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
  Future<void> _imageWork = Future.value();
  int _queuedImages = 0;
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
    if (method != 'transformImage' || _closed) return _invoke(method, args);
    if (_queuedImages >= 32) {
      throw const SourceException('busy', 'Too many queued image transforms');
    }
    // Encoded input and output coexist during composition. Admit one transform
    // per source, rather than multiplying that working set by reader/download
    // concurrency. Other hooks and host calls remain asynchronous.
    _queuedImages++;
    final result = _imageWork.then((_) => _invoke(method, args));
    _imageWork = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    try {
      return await result;
    } finally {
      _queuedImages--;
    }
  }

  Future<Object?> _invoke(String method, Map<String, Object?> args) async {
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

// Build containers through handles so nested bytes never pass through JSF's
// transfer JSON (one JS number per byte, followed by another typed-array copy).
JsValue _engineValue(JsRuntime runtime, JsValue uint8Array, Object? value) {
  if (value is Uint8List) {
    return runtime.callValue(uint8Array, [value]);
  }
  if (value is! List && value is! Map) return runtime.newValue(value);
  final result = runtime.newValue(value is List ? [] : <String, Object?>{});
  try {
    void set(Object key, Object? item) {
      final child = _engineValue(runtime, uint8Array, item);
      try {
        if (key is int) {
          result.setIndexValue(key, child);
        } else {
          result.setPropertyValue(key as String, child);
        }
      } finally {
        child.dispose();
      }
    }

    if (value is List) {
      for (var i = 0; i < value.length; i++) {
        set(i, value[i]);
      }
    } else {
      (value as Map).forEach((key, item) => set(key as String, item));
    }
    return result;
  } catch (_) {
    result.dispose();
    rethrow;
  }
}

// Separate binary buffers before JSF snapshots the JSON tree. Paths, rather
// than magic object keys, keep source-defined JSON unambiguous.
const _snapshotScript = r'''
(value => {
  let paths = [], buffers = [], active = new Set();
  function visit(value, path) {
    if (value instanceof Uint8Array) {
      paths.push(path);
      buffers.push(value.byteOffset === 0 && value.byteLength === value.buffer.byteLength
        ? value.buffer : value.buffer.slice(value.byteOffset, value.byteOffset + value.byteLength));
      return null;
    }
    if (value === null || typeof value === 'string' || typeof value === 'boolean' ||
        (typeof value === 'number' && Number.isFinite(value))) return value;
    if (typeof value !== 'object' ||
        (!Array.isArray(value) && Object.getPrototypeOf(value) !== Object.prototype &&
         Object.getPrototypeOf(value) !== null)) throw new Error('Expected JSON or Uint8Array');
    if (active.has(value) || path.length > 64) throw new Error('Cyclic or excessively nested value');
    active.add(value);
    const result = Array.isArray(value) ? new Array(value.length) : Object.create(null);
    for (const key of Object.keys(value)) result[key] = visit(value[key], [...path, key]);
    active.delete(value);
    return result;
  }
  try {
    return [visit(value, []), paths, buffers];
  } finally {
    // The recursive closure can form a GC cycle. Do not let that cycle retain
    // large buffers until QuickJS happens to run its cycle collector.
    value = paths = buffers = active = null;
  }
})
''';

Object? _portableValue(JsRuntime runtime, JsValue snapshot, JsValue value) {
  final packed = runtime.callValue(snapshot, [value]);
  try {
    Object? field(int index) {
      final item = packed.getIndexValue(index);
      try {
        return _portable(item.toDart());
      } finally {
        item.dispose();
      }
    }

    var result = field(0);
    final paths = field(1) as List;
    final buffers = packed.getIndexValue(2);
    try {
      for (var i = 0; i < paths.length; i++) {
        final buffer = buffers.getIndexValue(i);
        late Uint8List bytes;
        try {
          bytes = buffer.toBytes();
        } finally {
          buffer.dispose();
        }
        final path = paths[i] as List;
        if (path.isEmpty) {
          result = bytes;
          continue;
        }
        Object? parent = result;
        for (final key in path.take(path.length - 1)) {
          parent = parent is List
              ? parent[int.parse(key as String)]
              : (parent as Map)[key];
        }
        final key = path.last;
        if (parent is List) {
          parent[int.parse(key as String)] = bytes;
        } else {
          (parent as Map)[key] = bytes;
        }
      }
    } finally {
      buffers.dispose();
    }
    return result;
  } finally {
    packed.dispose();
  }
}

Object? _portable(Object? value) {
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
  final htmlCache = SourceHtmlCache();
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
    final uint8Array = runtime.evalValue('(buffer => new Uint8Array(buffer))');
    final snapshot = runtime.evalValue(_snapshotScript);
    final engine = runtime;
    runtime.registerHandleFunction('__ohoHost', (args) {
      if (hostCalls.length >= 128) {
        throw const SourceException('busy', 'Too many host calls');
      }
      final method = args[0].toDart();
      final arguments = _portableValue(engine, snapshot, args[1]);
      if (method == 'html.select' || method == 'html.query') {
        try {
          final parsedArgs = sourceObject(arguments, 'host arguments');
          final value = method == 'html.select'
              ? htmlCache.select(parsedArgs)
              : htmlCache.query(parsedArgs);
          return Future<Object?>.value(
            _engineValue(engine, uint8Array, {'ok': true, 'value': value}),
          );
        } catch (failure) {
          final error = failure is SourceException
              ? failure.toJson()
              : SourceException('hostError', '$failure').toJson();
          return Future<Object?>.value(
            _engineValue(engine, uint8Array, {'ok': false, 'error': error}),
          );
        }
      }
      final id = ++nextHostId;
      final result = Completer<Object?>();
      hostCalls[id] = result;
      parent.send({
        'type': 'host',
        'id': id,
        'method': method,
        'args': arguments,
        'invocation': args.length > 2 ? args[2].toDart() : null,
      });
      return result.future;
    });
    runtime.eval(sourceBootstrap, filename: 'oho-api-v1.js');
    runtime.eval(script, filename: 'source.js');
    final description = _portable(runtime.eval('__ohoLoad()'));
    // awaitValue snapshots its resolved value through transfer JSON. Keep the
    // actual result in an owned holder and await only the completion signal.
    final invoke = runtime.evalValue('''
      (async (method, args, holder) => {
        holder.value = await __ohoInvoke(method, args);
        return null;
      })
    ''');
    parent.send({
      'type': 'ready',
      'port': inbox.sendPort,
      'description': description,
    });
    inbox.listen((dynamic message) {
      if (message['type'] == 'close') {
        invoke.dispose();
        uint8Array.dispose();
        snapshot.dispose();
        engine.dispose();
        inbox.close();
        Isolate.exit(parent, {'type': 'closed'});
      } else if (message['type'] == 'hostResult') {
        // Pass a structured envelope, not an engine-specific exception.
        final pending = hostCalls.remove(message['id']);
        if (pending != null) {
          try {
            // JSF consumes this owned handle when resolving the host Future.
            pending.complete(
              _engineValue(engine, uint8Array, {
                'ok': message['ok'],
                'value': message['value'],
                'error': message['error'],
              }),
            );
          } catch (error, stack) {
            pending.completeError(error, stack);
          }
        }
      } else if (message['type'] == 'invoke') {
        unawaited(() async {
          try {
            final holder = engine.newValue(<String, Object?>{});
            try {
              final args = _engineValue(engine, uint8Array, message['args']);
              late JsValue promise;
              try {
                promise = engine.callValue(invoke, [
                  message['method'],
                  args,
                  holder,
                ]);
              } finally {
                args.dispose();
              }
              try {
                await engine.awaitValue(promise);
              } finally {
                promise.dispose();
              }
              final result = holder.getPropertyValue('value');
              try {
                final envelope = sourceObject(
                  _portableValue(engine, snapshot, result),
                  'plugin result',
                );
                parent.send({
                  'type': 'result',
                  'id': message['id'],
                  ...envelope,
                });
              } finally {
                result.dispose();
              }
            } finally {
              holder.dispose();
            }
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
