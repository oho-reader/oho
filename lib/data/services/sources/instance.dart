import 'dart:async';
import 'dart:collection';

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
import 'package:oho/data/services/sources/source_telemetry.dart';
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
    this._telemetry,
    this._onResult,
    this._nextRequestSequence,
    this._coverRetryDelay,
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
    Future<void> Function(Duration)? coverRetryDelay,
  }) async {
    final id = manifest.id;
    final storage = SourceHostStorage(id, store, secrets);
    var ready = false;
    final telemetry = SourceTelemetry(
      log,
      sourceId: id,
      isSecretSetting: (key) => storage.declarations[key]?['secret'] == true,
    );
    final host = SourceHost(
      telemetry: telemetry,
      cookies: cookies,
      interact: interact == null
          ? null
          : (_, args, cancelled) => interact(id, args, cancelled),
      composeImage: composeImage,
      read: storage.read,
      write: storage.write,
    );
    SourceRuntime? runtime;
    try {
      runtime = await runtimeFactory(script, (method, args) {
        if (!ready) {
          throw const SourceException('notReady', 'Source is not active');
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
        telemetry,
        onResult,
        nextRequestSequence,
        coverRetryDelay ?? Future<void>.delayed,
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
  final SourceTelemetry _telemetry;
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
  final Future<void> Function(Duration) _coverRetryDelay;
  int _requestSequence = 0;
  SourceDisplay get display =>
      SourceDisplay.fromJson(description['display'] as Map);

  void configureSettings(List<Map<String, Object?>> settings) {
    _storage.declarations = {
      for (final setting in settings) setting['key'] as String: setting,
    };
    _storage.invalidateSettings();
  }

  void invalidateSettingsCache() => _storage.invalidateSettings();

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

  Map<String, Object?> diagnosticSettings(Map<String, Object?> values) =>
      _telemetry.redactSettings(values);

  bool supports(String method) =>
      (_runtime.description['methods'] as List).contains(method);

  Future<Object?> call(String method, [Map<String, Object?> args = const {}]) =>
      _telemetry.traceCall(method, args, () => _invoke(method, args));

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
        _telemetry.recordValidationFailure(method, returned, error, stack);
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

  // Bound thumbnail downloads via a semaphore so slow requests never head-of-line block others.
  final _coverSemaphore = _AsyncSemaphore(4);

  Future<Uint8List> readCover(String url) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _coverSemaphore.run(() async {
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
      } on SourceException catch (error) {
        if (attempt >= 2 || _closed || !_retryableCoverError(error)) {
          rethrow;
        }
        await _coverRetryDelay(Duration(milliseconds: 300 * (attempt + 1)));
      }
    }
  }

  static bool _retryableCoverError(SourceException error) =>
      error is ImageHttpException
      ? error.status >= 500 || error.status == 429
      : const {
          'busy',
          'networkError',
          'timeout',
          'imageServerError',
        }.contains(error.code);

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
  Future<List<SearchFilter>> searchFilters({
    List<SearchFilter>? fallback,
  }) async {
    final value = supports('getSearchFilters')
        ? await call('getSearchFilters')
        : null;
    if (value == null) {
      return fallback ??
          [
            for (final item in description['searchFilters'] as List? ?? [])
              SearchFilter(sourceObject(item, 'filter')),
          ];
    }
    return [
      for (final item in value as List)
        SearchFilter(sourceObject(item, 'filter')),
    ];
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

class _AsyncSemaphore {
  _AsyncSemaphore(this._permits);

  int _permits;
  final _waiters = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() action) async {
    await _acquire();
    try {
      return await action();
    } finally {
      _release();
    }
  }

  Future<void> _acquire() {
    if (_permits > 0) {
      _permits--;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.addLast(completer);
    return completer.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete();
    } else {
      _permits++;
    }
  }
}
