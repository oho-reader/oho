import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/data/services/sources/source_methods.dart';
import 'package:oho/domain/source.dart';

/// Per-source telemetry seam shared by [SourceInstance] and [SourceHost].
///
/// Safe no-op when [log] is null so callers never branch on logger presence.
final class SourceTelemetry {
  SourceTelemetry(
    AppLog? log, {
    this.sourceId,
    this.sourceName,
    this.sourceVersion,
    this._isSecretSetting,
  }) : _log = log,
       _sourceReference = sourceId == null ? null : log?.reference(sourceId);

  final AppLog? _log;
  final String? sourceId;
  final String? sourceName;
  final String? sourceVersion;
  final String? _sourceReference;
  final bool Function(String key)? _isSecretSetting;
  final Set<String> _activeOperations = <String>{};
  final Map<String, String> _loggedSettings = <String, String>{};

  /// Redacts declared secret settings before emitting diagnostic context.
  Map<String, Object?> redactSettings(Map<String, Object?> values) => {
    for (final entry in values.entries)
      entry.key: _isSecretSetting?.call(entry.key) == true
          ? _log?.secret(entry.value) ?? '[REDACTED]'
          : entry.value,
  };

  /// Traces a source contract call with causal operation, policy, credential
  /// flow propagation, and bounded business metadata.
  Future<T> traceCall<T>(
    String method,
    Map<String, Object?> args,
    Future<T> Function() work,
  ) async {
    final logger = _log;
    if (logger == null) return work();
    final operation = logger.newOperation();
    final parent = logger.currentOperation;
    final watch = Stopwatch()..start();
    final page = args['page'] is int
        ? args['page']
        : args['pageIndex'] is int
        ? (args['pageIndex'] as int) + 1
        : null;
    final descriptor = SourceMethod.tryByName(method);
    final diagnosticArguments = _diagnosticArguments(method, descriptor, args);
    // Standalone searches/lists/actions remain business outcomes. Nested calls
    // and routine per-image/metadata hooks are evidence, not user operations.
    final policy = parent != null || (descriptor?.routine ?? false)
        ? LogPolicy.diagnostic
        : LogPolicy.operation;
    _activeOperations.add(operation);
    return logger.withContext(
      {
        if (sourceVersion != null) 'sourceVersion': sourceVersion,
        if (diagnosticArguments.isNotEmpty) 'arguments': diagnosticArguments,
        if (logger.context['credentialFlow'] == true ||
            method == 'onAction' ||
            method == 'onSettingChanged' &&
                args['key'] is String &&
                _isSecretSetting?.call(args['key']! as String) == true)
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
          sourceId: sourceId,
          sourceName: sourceName,
          reference: _sourceReference,
          parent: parent,
          fields: {'method': method, 'page': page},
        );
        try {
          // A source may recover from HTTP failures itself. Keep those attempts
          // as evidence until this source call has a definitive outcome.
          final result = await logger.inOperation(
            operation,
            work,
            policy: LogPolicy.attempt,
          );
          logger.record(
            LogLevel.info,
            'source',
            'call_completed',
            parent: parent,
            policy: policy,
            sourceId: sourceId,
            sourceName: sourceName,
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
              ..._result(method, result),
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
            sourceId: sourceId,
            sourceName: sourceName,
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

  /// Records `source.result_validation_failed` with bounded result structure.
  void recordValidationFailure(
    String method,
    Object? returned,
    SourceException error,
    StackTrace stack,
  ) {
    _log?.record(
      LogLevel.warning,
      'source',
      'result_validation_failed',
      sourceId: sourceId,
      sourceName: sourceName,
      fields: {
        'method': method,
        'resultStructure': _structure(returned),
        ..._result(method, returned),
      },
      error: error,
      stack: stack,
    );
  }

  /// Protects secret inputs, records host-level telemetry (`settings.get`,
  /// `store.get`, `log`), and wraps unhandled host errors with a causal
  /// `diagnosticOperation`.
  Future<T> traceHostCall<T>(
    String method,
    Map<String, Object?> args,
    Future<T> Function() dispatch, {
    bool fallbackAttribution = false,
  }) {
    final logger = _log;
    // Updated runtimes restore the explicitly supplied source-call context.
    // Keep single-call attribution only for older sources without context.
    if (fallbackAttribution &&
        logger != null &&
        logger.currentOperation == null &&
        _activeOperations.length == 1) {
      return logger.inOperation(
        _activeOperations.single,
        () => _runHostCall(method, args, dispatch),
      );
    }
    return _runHostCall(method, args, dispatch);
  }

  Future<T> _runHostCall<T>(
    String method,
    Map<String, Object?> args,
    Future<T> Function() dispatch,
  ) async {
    final logger = _log;
    if (args['namespace'] == 'secret') logger?.secret(args['value']);
    if (method == 'http.request' && args['headers'] is Map) {
      _protectHeaders(args['headers'] as Map);
    }
    try {
      final result = await dispatch();
      if (logger != null) {
        if (method == 'settings.get' && args['key'] is String) {
          _recordSettingRead(args['key']! as String, result);
        } else if (method == 'store.get' && args['namespace'] == 'secret') {
          logger.secret(result);
        } else if (method == 'log') {
          logger.record(
            LogLevel.info,
            'source',
            'script_message',
            policy: LogPolicy.diagnostic,
            sourceId: sourceId,
            sourceName: sourceName,
            reference: _sourceReference,
            message: '${args['message']}',
            fields: args['fields'] is Map
                ? Map<String, Object?>.from(args['fields'] as Map)
                : const {},
          );
        }
      }
      return result;
    } catch (error, stack) {
      // Describe invalid inputs without dumping credentials, HTML or crypto data.
      // The error carries its causal ID back through JS.
      if (logger != null &&
          !(error is SourceException && error.diagnosticOperation != null)) {
        final operation = logger.newOperation();
        final cancelled = error is SourceException && error.code == 'cancelled';
        logger.record(
          cancelled ? LogLevel.info : LogLevel.warning,
          method == 'http.request' ? 'http' : 'source',
          method == 'http.request' ? 'request_rejected' : 'host_call_failed',
          policy: cancelled ? LogPolicy.diagnostic : null,
          operation: operation,
          parent: logger.currentOperation,
          sourceId: sourceId,
          sourceName: sourceName,
          fields: {
            'method': method == 'http.request'
                ? args['method'] == null
                      ? 'GET'
                      : args['method'] is String
                      ? args['method']
                      : '[invalid method]'
                : method,
            if (method == 'http.request')
              'url': args['url'] is String
                  ? args['url']
                  : _structure(args['url']),
            ..._hostFailure(method, args),
            if (method == 'http.request') ...{
              'requestHeaders': _headers(
                args['headers'] is Map ? args['headers'] as Map : null,
              ),
              'requestBody':
                  _isAuthentication(
                    Uri.tryParse('${args['url']}') ?? Uri(),
                    logger.context,
                    body: args['body'],
                  )
                  ? {'omitted': 'Authentication payload'}
                  : args['body'],
            },
            'state': cancelled ? 'cancelled' : 'rejected',
          },
          error: error,
          stack: stack,
        );
        Error.throwWithStackTrace(
          SourceException(
            error is SourceException ? error.code : 'hostError',
            _errorMessage(error),
            stack: error is SourceException ? error.stack : null,
            diagnosticOperation: operation,
          ),
          stack,
        );
      }
      rethrow;
    }
  }

  /// Traces an HTTP request lifecycle, owning redirect credential latching,
  /// streaming partial-body retention, header protection, and causal error
  /// translation.
  Future<T> traceHttp<T>({
    required Uri uri,
    required String method,
    required Map<String, Object?> headers,
    required Object? body,
    required String responseType,
    required int timeoutMs,
    required Future<T> Function(HttpRequestTrace trace) execute,
  }) async {
    final logger = _log;
    final operation = logger?.newOperation();
    final parent = logger?.currentOperation;
    final watch = Stopwatch()..start();
    final trace = HttpRequestTrace._(
      telemetry: this,
      operation: operation,
      parent: parent,
      initialUri: uri,
      responseType: responseType,
      credentialFlow: _isAuthentication(
        uri,
        logger?.context ?? const {},
        body: body,
      ),
    );
    logger?.record(
      LogLevel.info,
      'http',
      'request_started',
      policy: LogPolicy.diagnostic,
      operation: operation,
      parent: parent,
      sourceId: sourceId,
      sourceName: sourceName,
      fields: {
        'method': method,
        'url': uri.toString(),
        'requestHeaders': _headers(headers),
        ..._authPresence(headers),
        'responseType': responseType,
        'timeoutMs': timeoutMs,
        if (parent == null)
          'attribution': 'Source did not provide an operation context',
      },
    );
    try {
      final result = await execute(trace)
          .timeout(Duration(milliseconds: timeoutMs));
      trace._outcome = 'completed';
      return result;
    } on TimeoutException catch (error, stack) {
      trace._failure = error;
      trace._failureStack = stack;
      trace._outcome = 'timeout';
      throw SourceException(
        'timeout',
        'HTTP request timed out',
        diagnosticOperation: operation,
      );
    } on DioException catch (error, stack) {
      trace._sentHeaders = error.requestOptions.headers;
      trace._responseHeaders = error.response?.headers.map;
      trace._failure = SourceException(
        'networkError',
        '${error.type.name}: ${error.message}',
      );
      trace._failureStack = stack;
      if (error.type == DioExceptionType.cancel) trace._outcome = 'cancelled';
      throw SourceException(
        error.type == DioExceptionType.cancel ? 'cancelled' : 'networkError',
        '${error.message}',
        diagnosticOperation: operation,
      );
    } catch (error, stack) {
      trace._failure = error;
      trace._failureStack = stack;
      throw SourceException(
        error is SourceException ? error.code : 'hostError',
        _errorMessage(error),
        stack: error is SourceException ? error.stack : null,
        diagnosticOperation: operation,
      );
    } finally {
      if (!trace._responseComplete &&
          trace._responseBytes > 0 &&
          trace._responseBuffer != null) {
        trace._responseText = responseType == 'bytes'
            ? null
            : utf8.decode(
                trace._responseBuffer!.toBytes(),
                allowMalformed: true,
              );
      }
      _protectHeaders(trace._sentHeaders ?? headers);
      _protectHeaders(trace._responseHeaders);
      final quiet =
          trace._outcome == 'cancelled' ||
          (trace._outcome == 'completed' && (trace._httpStatus ?? 0) < 400);
      logger?.record(
        quiet ? LogLevel.info : LogLevel.warning,
        'http',
        'request_finished',
        policy: quiet ? LogPolicy.diagnostic : null,
        operation: operation,
        parent: parent,
        reference: _sourceReference,
        sourceId: sourceId,
        sourceName: sourceName,
        error: trace._failure,
        stack: trace._failureStack,
        fields: {
          'url': uri.toString(),
          'finalUrl': trace._finalUri.toString(),
          'method': method,
          'state': trace._outcome,
          'status': trace._httpStatus,
          'durationMs': watch.elapsedMilliseconds,
          'requestHeaders': _headers(trace._sentHeaders ?? headers),
          ..._authPresence(trace._sentHeaders ?? headers),
          'responseHeaders': _headers(trace._responseHeaders, response: true),
          'requestBody': trace._credentialFlow
              ? {'omitted': 'Authentication payload'}
              : body,
          'responseBody': trace._credentialFlow
              ? {'omitted': 'Authentication payload'}
              : responseType == 'bytes'
              ? {'omitted': 'Binary payload'}
              : trace._responseText,
          'responseBytes': trace._responseBytes,
          if (!trace._responseComplete && trace._responseBytes > 0)
            'responseIncomplete': true,
        },
      );
    }
  }

  void _recordSettingRead(String key, Object? value) {
    final diagnosticValue = _isSecretSetting?.call(key) == true
        ? _log?.secret(value) ?? '[REDACTED]'
        : value;
    final encoded = jsonEncode(diagnosticValue);
    if (_loggedSettings[key] != encoded) {
      _loggedSettings[key] = encoded;
      // Durable for diagnostic exports, but trace-level so default UI stays clean.
      _log?.record(
        LogLevel.trace,
        'source',
        'configuration',
        sourceId: sourceId,
        sourceName: sourceName,
        fields: {'key': key, 'value': diagnosticValue},
      );
    }
  }

  Map<String, Object?> _diagnosticArguments(
    String method,
    SourceMethod? descriptor,
    Map<String, Object?> args,
  ) {
    if (method == 'onAction' && args['values'] is Map) {
      // Login forms may use arbitrary field names. Never inherit their values.
      _log?.secret(args['values']);
    }
    if (method == 'onSettingChanged' && args['key'] is String) {
      redactSettings({args['key']! as String: args['value']});
    }
    return {
      for (final key in descriptor?.argumentKeys ?? const <String>{})
        if (args.containsKey(key)) key: _business(args[key]),
      if ((descriptor == SourceMethod.resolveImage ||
              descriptor == SourceMethod.onImageError) &&
          args['page'] is Map)
        'page': {
          for (final key in ['id', 'url', 'width', 'height'])
            if ((args['page'] as Map).containsKey(key))
              key: _business((args['page'] as Map)[key]),
        },
      if (descriptor == SourceMethod.transformImage) ...{
        'inputStructure': _structure(args['bytes']),
        'transformStructure': _structure(args['context']),
      },
    };
  }

  // Remember transport credentials before logging bodies that may echo them
  // under arbitrary field names. Never include the original headers in logs.
  void _protectHeaders(Map? headers) {
    final logger = _log;
    if (logger == null) return;
    for (final entry in (headers ?? const {}).entries) {
      final key = '${entry.key}'.toLowerCase();
      if (!LogRedaction.sensitive(key)) continue;
      final values = entry.value is Iterable
          ? entry.value as Iterable
          : [entry.value];
      for (final value in values) {
        if (value is! String) continue;
        logger.secret(value);
        if (key == 'authorization' || key == 'proxy-authorization') {
          final separator = value.indexOf(' ');
          if (separator >= 0) {
            logger.secret(value.substring(separator + 1).trim());
          }
        }
        if (key == 'cookie' || key == 'set-cookie') {
          final pairs = key == 'cookie'
              ? value.split(';')
              : [value.split(';').first];
          for (final pair in pairs) {
            final separator = pair.indexOf('=');
            if (separator < 0) continue;
            var secret = pair.substring(separator + 1).trim();
            if (secret.length >= 2 &&
                secret.startsWith('"') &&
                secret.endsWith('"')) {
              secret = secret.substring(1, secret.length - 1);
            }
            logger.secret(secret);
          }
        }
      }
    }
  }

  static Map<String, Object?> _result(String method, Object? value) {
    final descriptor = SourceMethod.tryByName(method);
    if (descriptor == SourceMethod.onAction ||
        descriptor == SourceMethod.onSettingChanged) {
      return {};
    }
    if (value is Uint8List) return {'bytes': value.length};
    if (value is List) return {'count': value.length};
    if (value is! Map) return {};
    return {
      if (value['items'] is List) 'count': (value['items'] as List).length,
      if (value['pages'] is List) 'pageCount': (value['pages'] as List).length,
      if (value['sections'] is List)
        'sectionCount': (value['sections'] as List).length,
      for (final key in [
        'totalPages',
        'nextCursor',
        'prevCursor',
        'position',
        'hasMore',
        'singlePage',
        'isLiked',
        'likesCount',
      ])
        if (value.containsKey(key) &&
            (value[key] == null ||
                value[key] is String ||
                value[key] is num ||
                value[key] is bool))
          key: _business(value[key]),
      if (descriptor == SourceMethod.getComic && value['id'] is String)
        'returnedComicId': value['id'],
      if ((descriptor == SourceMethod.getChapter ||
              descriptor == SourceMethod.getGallery) &&
          value['id'] is String)
        'returnedChapterId': value['id'],
      if (descriptor == SourceMethod.resolveImage ||
          descriptor == SourceMethod.resolveCover ||
          descriptor == SourceMethod.onImageError) ...{
        if (value['url'] is String) 'resolvedUrl': value['url'],
        'transformed': value['transform'] != null,
        'retryContextPresent': value['retryContext'] != null,
      },
    };
  }

  // Filter selections/seek targets are business data, not arbitrary runtime context.
  static Object? _business(Object? value) {
    var budget = 128;
    Object? select(Object? item, int depth) {
      if (--budget < 0 || depth >= 4) {
        return {'omitted': 'Business value limit'};
      }
      if (item is String) return _clip(item, 2048);
      if (item == null || item is num || item is bool) return item;
      if (item is Map) {
        return {
          for (final entry in item.entries.take(64))
            '${entry.key}': select(entry.value, depth + 1),
          if (item.length > 64) 'omittedFields': item.length - 64,
        };
      }
      if (item is List && item is! Uint8List) {
        return [
          for (final element in item.take(64)) select(element, depth + 1),
          if (item.length > 64) {'omittedItems': item.length - 64},
        ];
      }
      return _structure(item);
    }

    return select(value, 0);
  }

  static Map<String, Object?> _hostFailure(
    String method,
    Map<String, Object?> args,
  ) => {
    'inputStructure': _structure(args),
    if (method == 'html.select' && args['selector'] is String)
      'selector': _clip(args['selector']! as String, 512),
    if (method.startsWith('store.') || method == 'settings.get') ...{
      'key': args['key'] is String
          ? _clip(args['key']! as String, 512)
          : _structure(args['key']),
      'namespace': args['namespace'] is String
          ? _clip(args['namespace']! as String, 64)
          : _structure(args['namespace']),
    },
    if (method == 'webview.open' || method.startsWith('cookies.'))
      'url': args['url'] is String ? args['url'] : _structure(args['url']),
  };

  static bool _isAuthentication(
    Uri uri,
    Map<String, Object?> context, {
    Object? body,
  }) =>
      context['credentialFlow'] == true ||
      _loginSubmission(body) ||
      uri.pathSegments.any(
        (segment) => RegExp(
          r'^(?:login|log-in|signin|sign-in|signup|sign-up|register|oauth\d*|token|refresh[-_]?token|auth|authenticate|authorize|authorization|session)s?(?:\.(?:php|json))?$',
          caseSensitive: false,
        ).hasMatch(segment),
      );

  static bool _loginSubmission(Object? body) {
    bool loginKey(String key) =>
        RegExp(r'password|passwd|^(?:pwd|clientsecret|granttype)$')
            .hasMatch(key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), ''));
    if (body is Map) return body.keys.any((key) => loginKey('$key'));
    if (body is String) {
      return RegExp(
        r'''["']?(?:password|passwd|pwd|client_secret|grant_type)["']?\s*[:=]''',
        caseSensitive: false,
      ).hasMatch(body);
    }
    return false;
  }

  static Map<String, Object?> _headers(Map? values, {bool response = false}) {
    const requestKeys = {
      'content-type',
      'accept',
      'accept-language',
      'range',
      'referer',
      'origin',
      'user-agent',
      'if-none-match',
      'if-modified-since',
    };
    const responseKeys = {
      'content-type',
      'content-length',
      'content-range',
      'content-encoding',
      'retry-after',
      'etag',
      'last-modified',
      'cache-control',
      'vary',
      'server',
      'x-request-id',
      'request-id',
      'x-correlation-id',
      'traceparent',
      'cf-ray',
      'x-ratelimit-limit',
      'x-ratelimit-remaining',
      'x-ratelimit-reset',
    };
    return {
      for (final entry in (values ?? const {}).entries)
        if ((response ? responseKeys : requestKeys).contains(
          '${entry.key}'.toLowerCase(),
        ))
          '${entry.key}'.toLowerCase(): entry.value is String
              ? _clip(entry.value as String, 1024)
              : entry.value is List &&
                    (entry.value as List).every((value) => value is String)
              ? [
                  for (final value in (entry.value as List).take(8))
                    _clip(value as String, 1024),
                ]
              : _structure(entry.value),
    };
  }

  static Map<String, Object?> _authPresence(Map? values) {
    final normalized = {
      for (final entry in (values ?? const {}).entries)
        '${entry.key}'.toLowerCase(): entry.value,
    };
    final authorization = normalized['authorization'];
    final scheme = authorization is String
        ? authorization.split(RegExp(r'\s+')).first.toLowerCase()
        : null;
    return {
      'authorizationPresent': authorization != null,
      if (scheme != null)
        'authorizationScheme':
            {'bearer', 'basic', 'digest', 'negotiate'}.contains(scheme)
            ? scheme
            : 'other',
      'cookiePresent': normalized['cookie'] != null,
      if (normalized['cookie'] is String)
        'cookieCount': (normalized['cookie']! as String)
            .split(';')
            .where((part) => part.contains('='))
            .length,
      'credentialHeaderNames': [
        for (final key in normalized.keys)
          if (normalized[key] != null && LogRedaction.sensitive(key)) key,
      ],
    };
  }

  /// Describes field names/types/counts without retaining scalar payload values.
  static Object _structure(Object? value) {
    var budget = 160;
    Object describe(Object? item, int depth) {
      if (--budget < 0 || depth >= 5) return {'omitted': 'Structure limit'};
      if (item == null) return 'null';
      if (item is Uint8List) return {'type': 'binary', 'bytes': item.length};
      if (item is String) return {'type': 'string', 'length': item.length};
      if (item is num) return 'number';
      if (item is bool) return 'boolean';
      if (item is Map) {
        return {
          'type': 'object',
          'fieldCount': item.length,
          'fields': [
            for (final entry in item.entries.take(24))
              {
                'name': '${entry.key}',
                'shape': describe(entry.value, depth + 1),
              },
          ],
          if (item.length > 24) 'omittedFields': item.length - 24,
        };
      }
      if (item is List) {
        return {
          'type': 'array',
          'count': item.length,
          if (item.isNotEmpty) 'item': describe(item.first, depth + 1),
        };
      }
      return {'type': item.runtimeType.toString()};
    }

    return describe(value, 0);
  }

  static String _errorMessage(Object error) => switch (error) {
    SourceException() => error.message,
    FormatException() => '${error.message} (offset ${error.offset})',
    _ => '$error',
  };

  static String _clip(String value, int limit) =>
      value.length <= limit ? value : '${value.substring(0, limit)}[truncated]';
}

/// Scoped handle passed into [SourceTelemetry.traceHttp].
final class HttpRequestTrace {
  HttpRequestTrace._({
    required this._telemetry,
    required this._operation,
    required this._parent,
    required Uri initialUri,
    required this._responseType,
    required this._credentialFlow,
  }) : _finalUri = initialUri;

  final SourceTelemetry _telemetry;
  final String? _operation;
  final String? _parent;
  final String _responseType;
  bool _credentialFlow;
  Uri _finalUri;
  int? _httpStatus;
  String _outcome = 'failed';
  Object? _failure;
  StackTrace? _failureStack;
  Map<String, dynamic>? _sentHeaders;
  Map<String, dynamic>? _responseHeaders;
  String? _responseText;
  BytesBuilder? _responseBuffer;
  bool _responseComplete = false;
  int _responseBytes = 0;

  void recordResponseMeta({
    int? status,
    Map<String, dynamic>? sentHeaders,
    Map<String, dynamic>? responseHeaders,
  }) {
    _httpStatus = status;
    _sentHeaders = sentHeaders;
    _responseHeaders = responseHeaders;
  }

  void recordRedirect({
    required Uri from,
    required Uri to,
    required int status,
    required String method,
    required String nextMethod,
    Map<String, dynamic>? sentHeaders,
    Map<String, dynamic>? responseHeaders,
  }) {
    _credentialFlow =
        _credentialFlow ||
        SourceTelemetry._isAuthentication(
          to,
          _telemetry._log?.context ?? const {},
        );
    _finalUri = to;
    _telemetry._log?.record(
      LogLevel.info,
      'http',
      'redirect',
      policy: LogPolicy.diagnostic,
      operation: _operation,
      parent: _parent,
      sourceId: _telemetry.sourceId,
      sourceName: _telemetry.sourceName,
      fields: {
        'url': from.toString(),
        'finalUrl': to.toString(),
        'status': status,
        'method': method,
        'nextMethod': nextMethod,
        'requestHeaders': SourceTelemetry._headers(sentHeaders),
        ...SourceTelemetry._authPresence(sentHeaders),
        'responseHeaders': SourceTelemetry._headers(
          responseHeaders,
          response: true,
        ),
      },
    );
  }

  /// Streams response chunks under [maxBytes], retaining any partial prefix
  /// internally so timeout or limit failures automatically report incomplete
  /// body evidence.
  Future<({Uint8List bytes, String? text})> captureBodyStream(
    Stream<List<int>> stream, {
    required int maxBytes,
  }) async {
    final bytes = BytesBuilder(copy: false);
    _responseBuffer = bytes;
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > maxBytes) {
        throw const SourceException('limitExceeded', 'Response body too large');
      }
      bytes.add(chunk);
      _responseBytes = bytes.length;
    }
    final data = bytes.takeBytes();
    _responseComplete = true;
    final text = _responseType == 'bytes'
        ? null
        : utf8.decode(data, allowMalformed: true);
    _responseText = text;
    return (bytes: data, text: text);
  }
}
