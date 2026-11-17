import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/contract/settings.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/host_storage.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/services/sources/source_diagnostics.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/domain/source_constraints.dart';

/// A loaded source; all consumers call through this interface, never the engine.
class SourceInstance {
  SourceInstance._(
    this.manifest,
    this._runtime,
    this._host,
    this._storage,
    this.log,
    this._sourceReference,
    this._activeOperations,
    this._onResult,
    this._nextRequestSequence,
  );
  static Future<SourceInstance> create(
    SourceManifest manifest,
    String script, {
    required SourcesStore store,
    required SourceSecrets secrets,
    required CookieJar cookies,
    required SourceRuntimeFactory runtimeFactory,
    SourceInteraction? interact,
    SourceHostCall? composeImage,
    AppLog? log,
    Future<void> Function(String method, Object? result, int requestSequence)?
    onResult,
    int Function()? nextRequestSequence,
  }) async {
    final id = manifest.id;
    final storage = SourceHostStorage(id, store, secrets);
    var ready = false;
    final sourceReference = log?.reference(id);
    final activeOperations = <String>{};
    final host = SourceHost(
      log: log,
      sourceReference: sourceReference,
      sourceId: id,
      sourceName: manifest.name,
      cookies: cookies,
      interact: interact == null
          ? null
          : (_, args, cancelled) => interact(id, args, cancelled),
      composeImage: composeImage,
      read: storage.read,
      write: storage.write,
      isSecretSetting: (key) => storage.declarations[key]?['secret'] == true,
    );
    SourceRuntime? runtime;
    try {
      runtime = await runtimeFactory(script, (method, args) {
        if (!ready) {
          throw const SourceException('notReady', 'Source is not active');
        }
        // Updated runtimes restore the explicitly supplied source-call context.
        // Keep single-call attribution only for older sources without context.
        if (log != null &&
            log.currentOperation == null &&
            activeOperations.length == 1) {
          return log.inOperation(
            activeOperations.single,
            () => host.call(method, args),
          );
        }
        return host.call(method, args);
      });
      final description = runtime.description;
      validateSourceDescription(description);
      storage.declarations = {
        for (final value in description['settings'] as List)
          (value as Map)['key'] as String: Map<String, Object?>.from(value),
      };
      ready = true;
      return SourceInstance._(
        manifest,
        runtime,
        host,
        storage,
        log,
        sourceReference,
        activeOperations,
        onResult,
        nextRequestSequence,
      );
    } catch (_) {
      try {
        await runtime?.close();
      } finally {
        await host.close();
      }
      rethrow;
    }
  }

  final AppLog? log;
  final String? _sourceReference;
  final Set<String> _activeOperations;
  final SourceManifest manifest;
  final SourceRuntime _runtime;
  final SourceHost _host;
  final SourceHostStorage _storage;
  final Future<void> Function(
    String method,
    Object? result,
    int requestSequence,
  )?
  _onResult;
  final int Function()? _nextRequestSequence;
  int _requestSequence = 0;
  SourceDisplay get display =>
      SourceDisplay.fromJson(description['display'] as Map);

  void configureSettings(List<Map<String, Object?>> settings) =>
      _storage.declarations = {
        for (final setting in settings) setting['key'] as String: setting,
      };

  Future<Object?> openWebView(Map<String, Object?> args) =>
      _host.call('webview.open', args);

  Future<Object?> settingValue(String key) =>
      _host.call('settings.get', {'key': key});
  bool _closed = false;
  bool get isClosed => _closed;
  Map<String, Object?> get description =>
      Map.unmodifiable(_runtime.description);
  String pagination(String method) => sourcePagination(description, method);
  String get readingMode => description['readingMode'] as String? ?? 'chapters';
  Map<String, Object?> pageArguments(
    String method,
    int page, {
    String? cursor,
    Map<String, Object?>? seek,
  }) {
    final mode = pagination(method);
    if (seek != null) {
      final args = <String, Object?>{'seek': seek};
      if (cursor != null) args['cursor'] = cursor;
      validateSourceListRequest(method, args, pagination: mode);
      return args;
    }
    if (page < 1 ||
        (mode == 'cursor' && page > 1 && cursor == null) ||
        (mode == 'page' && cursor != null) ||
        (cursor != null && cursor.isEmpty)) {
      throw const SourceException('invalidData', 'Invalid page/cursor request');
    }
    return mode == 'cursor' ? {'cursor': cursor} : {'page': page};
  }

  Map<String, Object?> diagnosticSettings(Map<String, Object?> values) => {
    for (final entry in values.entries)
      entry.key: _storage.declarations[entry.key]?['secret'] == true
          ? log?.secret(entry.value) ?? '[REDACTED]'
          : entry.value,
  };

  Map<String, Object?> _diagnosticArguments(
    String method,
    Map<String, Object?> args,
  ) {
    if (method == 'onAction' && args['values'] is Map) {
      // Login forms may use arbitrary field names. Never inherit their values.
      log?.secret(args['values']);
    }
    if (method == 'onSettingChanged' && args['key'] is String) {
      diagnosticSettings({args['key']! as String: args['value']});
    }
    return SourceDiagnostics.arguments(method, args);
  }

  bool supports(String method) =>
      (_runtime.description['methods'] as List).contains(method);

  Future<Object?> call(
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    final logger = log;
    if (logger == null) return _invoke(method, args);
    final operation = logger.newOperation();
    final parent = logger.currentOperation;
    final watch = Stopwatch()..start();
    final page = args['page'] is int
        ? args['page']
        : args['pageIndex'] is int
        ? (args['pageIndex'] as int) + 1
        : null;
    final diagnosticArguments = _diagnosticArguments(method, args);
    // Standalone searches/lists/actions remain business outcomes. Nested calls
    // and per-image mechanisms are evidence, not additional user operations.
    final policy =
        parent != null ||
            {
              'resolveCover',
              'resolveImage',
              'transformImage',
              'onImageError',
              'getThumbnails',
              'getSettings',
              'getListFilters',
            }.contains(method)
        ? LogPolicy.diagnostic
        : LogPolicy.operation;
    _activeOperations.add(operation);
    return logger.withContext(
      {
        'sourceVersion': manifest.version,
        if (diagnosticArguments.isNotEmpty) 'arguments': diagnosticArguments,
        if (logger.context['credentialFlow'] == true ||
            method == 'onAction' ||
            method == 'onSettingChanged' &&
                _storage.declarations[args['key']]?['secret'] == true)
          'credentialFlow': true,
        for (final key in ['comicId', 'chapterId', 'pageIndex', 'query', 'url'])
          if (diagnosticArguments[key] != null) key: diagnosticArguments[key],
      },
      () => logger.inOperation(operation, () async {
        logger.record(
          LogLevel.info,
          'source',
          'call_started',
          policy: policy,
          sourceId: manifest.id,
          sourceName: manifest.name,
          reference: _sourceReference,
          parent: parent,
          fields: {'method': method, 'page': page},
        );
        try {
          // A source may recover from HTTP failures itself. Keep those attempts
          // as evidence until this source call has a definitive outcome.
          final result = await logger.inOperation(
            operation,
            () => _invoke(method, args),
            policy: LogPolicy.attempt,
          );
          logger.record(
            LogLevel.info,
            'source',
            'call_completed',
            parent: parent,
            policy: policy,
            sourceId: manifest.id,
            sourceName: manifest.name,
            reference: _sourceReference,
            fields: {
              'method': method,
              'durationMs': watch.elapsedMilliseconds,
              'page': page,
              if (method == 'getComic' && result is Map)
                'comicTitle': result['title'],
              if ((method == 'getChapter' || method == 'getGallery') &&
                  result is Map)
                'chapterTitle': result['title'],
              ...SourceDiagnostics.result(method, result),
            },
          );
          return result;
        } catch (error, stack) {
          final cancelled =
              error is SourceException &&
              {'cancelled', 'runtimeClosed'}.contains(error.code);
          logger.record(
            cancelled ? LogLevel.trace : LogLevel.warning,
            'source',
            cancelled ? 'call_cancelled' : 'call_failed',
            parent: parent,
            policy: cancelled
                ? policy
                : parent == null
                ? null
                : LogPolicy.attempt,
            sourceId: manifest.id,
            sourceName: manifest.name,
            reference: _sourceReference,
            fields: {
              'method': method,
              'durationMs': watch.elapsedMilliseconds,
              'page': page,
            },
            error: error,
            stack: stack,
          );
          rethrow;
        } finally {
          _activeOperations.remove(operation);
        }
      }),
    );
  }

  Future<Object?> _invoke(String method, Map<String, Object?> args) async {
    final sequence = _nextRequestSequence?.call() ?? ++_requestSequence;
    final result = await _invokeValidated(method, args);
    if (_closed) {
      throw const SourceException('runtimeClosed', 'Source is closed');
    }
    await _onResult?.call(method, result, sequence);
    return result;
  }

  Future<Object?> _invokeValidated(
    String method,
    Map<String, Object?> args,
  ) async {
    if (_closed) {
      throw const SourceException('runtimeClosed', 'Source is closed');
    }
    if (!sourceMethods.contains(method) || !supports(method)) {
      throw SourceException('unsupported', 'Source does not implement $method');
    }
    Object? returned;
    var received = false;
    try {
      validateSourceListRequest(method, args, pagination: pagination(method));
      final value = await _runtime.invoke(method, args);
      returned = value;
      received = true;
      validateSourceResult(
        method,
        value,
        pagination: pagination(method),
        display: display,
        readingMode: readingMode,
      );
      if ({
            'search',
            'getList',
            'getFavoriteComics',
            'getThumbnails',
          }.contains(method) &&
          value is Map &&
          value['nextCursor'] != null &&
          value['nextCursor'] == args['cursor']) {
        throw const SourceException('invalidData', 'Repeated cursor');
      }
      if (method == 'transformImage' && value is! Uint8List) {
        throw const SourceException(
          'invalidData',
          'transformImage must return Uint8Array',
        );
      }
      // Each online response owns its display snapshot. Never enrich it from
      // canonical content or an earlier detail response.
      Map<String, Object?> summary(Object? raw) {
        final data = sourceObject(raw, 'comic');
        _checkReadingMode(data['readingMode'] as String? ?? readingMode);
        return {
          'readingMode': readingMode,
          ...data,
          if (data['readingMode'] == null) 'readingMode': readingMode,
        };
      }

      if ({
        'search',
        'getList',
        'getFavoriteComics',
        'getRecommendations',
      }.contains(method)) {
        final data = sourceObject(value, 'comic page');
        return {
          ...data,
          'items': [for (final item in data['items'] as List) summary(item)],
        };
      }
      if (method == 'getHome') {
        final data = sourceObject(value, 'home');
        return {
          ...data,
          'sections': [
            for (final raw in data['sections'] as List)
              {
                ...sourceObject(raw, 'section'),
                'comics': [
                  for (final item in (raw as Map)['comics'] as List)
                    summary(item),
                ],
              },
          ],
        };
      }
      if (method == 'getComic') {
        final data = sourceObject(value, 'comic');
        if (data['observed'] == false) {
          throw const SourceException(
            'invalidData',
            'Comic details require a fresh source observation',
          );
        }
        if (data['id'] != args['comicId']) {
          throw const SourceException(
            'invalidData',
            'Comic detail ID does not match request',
          );
        }
        return summary(data);
      }
      return value;
    } on SourceException catch (error, stack) {
      if (received) {
        log?.record(
          LogLevel.warning,
          'source',
          'result_validation_failed',
          sourceId: manifest.id,
          sourceName: manifest.name,
          fields: {
            'method': method,
            'resultStructure': SourceDiagnostics.structure(returned),
            ...SourceDiagnostics.result(method, returned),
          },
          error: error,
          stack: stack,
        );
      }
      if ({'runtimeClosed', 'timeout'}.contains(error.code)) await close();
      rethrow;
    }
  }

  void _checkReadingMode(String mode) {
    if (mode == 'gallery' ? !supports('getGallery') : !supports('getChapter')) {
      throw const SourceException(
        'invalidData',
        'Comic readingMode needs matching hooks',
      );
    }
  }

  // Bound thumbnail downloads so a long list cannot exhaust the host's slots.
  final _coverSlots = List.generate(4, (_) => Future<void>.value());
  int _nextCoverSlot = 0;

  Future<Uint8List> readCover(String url) {
    final slot = _nextCoverSlot++ % _coverSlots.length;
    final result = _coverSlots[slot].then((_) async {
      if (_closed) {
        throw const SourceException('runtimeClosed', 'Source is closed');
      }
      final request = supports('resolveCover')
          ? Map<String, Object?>.from(
              await call('resolveCover', {'url': url}) as Map,
            )
          : <String, Object?>{'url': url};
      return _readImageRequest(request);
    });
    _coverSlots[slot] = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  /// Thumbnail requests use source cookies/headers but never body recovery hooks.
  Future<Uint8List> readThumbnail(Map<String, Object?> request) {
    validateImageRequest(request);
    if (request['transform'] != null) {
      throw const SourceException('invalidData', '缩略图只允许声明图像和裁切');
    }
    return _transportImage(request);
  }

  /// Resolve once; only recoverable transport failures reach onImageError.
  Future<Uint8List> readImage(Map<String, Object?> args) async {
    var request = Map<String, Object?>.from(
      await call('resolveImage', args) as Map,
    );
    Uint8List bytes;
    Object? original;
    for (var attempt = 0; ; attempt++) {
      try {
        bytes = await _transportImage(request);
        break;
      } on SourceException catch (error) {
        original ??= error;
        if (attempt >= 3 ||
            !supports('onImageError') ||
            !{
              'networkError',
              'timeout',
              'imageServerError',
            }.contains(error.code)) {
          rethrow;
        }
        final replacement = await call('onImageError', {
          ...args,
          'request': request,
          'error': {
            ...error.toJson(),
            if (error is ImageHttpException) 'status': error.status,
          },
          'attempt': attempt + 1,
        });
        if (replacement == null) throw original;
        final next = Map<String, Object?>.from(replacement as Map);
        if (!next.containsKey('retryContext') &&
            request.containsKey('retryContext')) {
          next['retryContext'] = request['retryContext'];
        }
        request = next;
      }
    }
    return _transformImage(bytes, request);
  }

  Future<Uint8List> _transportImage(Map<String, Object?> request) async {
    final response = await _host.call('http.request', {
      'url': request['url'],
      'headers': request['headers'],
      'responseType': 'bytes',
    }) as Map;
    final status = response['status'] as int;
    if (status < 200 || status >= 300) {
      throw ImageHttpException(status);
    }
    return response['body'] as Uint8List;
  }

  Future<Uint8List> _transformImage(
    Uint8List bytes,
    Map<String, Object?> request,
  ) async {
    if (request['transform'] != null) {
      return await call('transformImage', {
        'bytes': bytes,
        'context': request['transform'],
      }) as Uint8List;
    }
    return bytes;
  }

  Future<Uint8List> _readImageRequest(Map<String, Object?> request) async =>
      _transformImage(await _transportImage(request), request);

  Future<List<Map<String, Object?>>> settings() async {
    final value = supports('getSettings')
        ? await call('getSettings')
        : description['settings'];
    return parseSourceSettings(value);
  }

  /// Fresh per call. The source may cache remotely loaded declarations itself.
  Future<List<SearchFilter>> listFilters(
    Map<String, Object?> target, {
    List<SearchFilter>? fallback,
  }) async {
    final value = supports('getListFilters')
        ? await call('getListFilters', {'target': target})
        : null;
    if (value == null) {
      return fallback ??
          [
            for (final item in description['listFilters'] as List? ?? [])
              SearchFilter(sourceObject(item, 'filter')),
          ];
    }
    return [
      for (final item in value as List)
        SearchFilter(sourceObject(item, 'filter')),
    ];
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _host.cancelInteraction();
    try {
      await _runtime.close();
    } finally {
      await _host.close();
    }
  }
}
