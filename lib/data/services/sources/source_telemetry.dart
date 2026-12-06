import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/log_value.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/data/services/sources/source_methods.dart';
import 'package:oho/domain/source.dart';

/// Per-source telemetry seam shared by [SourceInstance] and [SourceHost].
///
/// Safe no-op when [log] is null so callers never branch on logger presence.
final class SourceTelemetry {
  SourceTelemetry(AppLog? log, {this.sourceId, this._isSecretSetting})
    : _log = log;

  final AppLog? _log;
  final String? sourceId;
  final bool Function(String key)? _isSecretSetting;
  final Expando<bool> _httpRecorded = Expando<bool>('http failure recorded');
  final List<({int seq, Map<String, Object?> summary})> _recentHttp = [];
  int _httpSeq = 0;

  void _recordRecentHttp(Map<String, Object?> summary) {
    _recentHttp.add((seq: ++_httpSeq, summary: summary));
    if (_recentHttp.length > 6) {
      _recentHttp.removeRange(0, _recentHttp.length - 6);
    }
  }

  List<Map<String, Object?>> _httpSince(int startSeq) {
    final matched = [
      for (final item in _recentHttp)
        if (item.seq > startSeq) item.summary,
    ];
    if (matched.length <= 3) return matched;
    return matched.sublist(matched.length - 3);
  }

  /// Redacts declared secret settings before emitting diagnostic context.
  Map<String, Object?> redactSettings(Map<String, Object?> values) => {
    for (final entry in values.entries)
      entry.key: _isSecretSetting?.call(entry.key) == true
          ? LogRedaction.marker
          : LogRedaction.redactValue(entry.value),
  };

  /// Traces a source contract call: quiet on success unless verbose is on,
  /// deduplicated error on failure.
  Future<T> traceCall<T>(
    String method,
    Map<String, Object?> args,
    Future<T> Function() work,
  ) async {
    final logger = _log;
    if (logger == null) return work();
    final watch = Stopwatch()..start();
    final keyArgs = _extractKeyArgs(method, args);
    final httpStart = _httpSeq;
    try {
      final result = await work();
      if (logger.verbose) {
        logger.debug(
          'source',
          '$method (${watch.elapsedMilliseconds}ms)',
          sourceId: sourceId,
          fields: {...keyArgs, ..._compactResult(method, result)},
        );
      }
      return result;
    } catch (error, stack) {
      if (AppLog.isCancelled(error)) {
        if (logger.verbose) {
          logger.debug(
            'source',
            '$method cancelled (${watch.elapsedMilliseconds}ms)',
            sourceId: sourceId,
            fields: keyArgs,
          );
        }
      } else {
        final httpTrail = _httpSince(httpStart);
        logger.error(
          'source',
          '$method failed (${watch.elapsedMilliseconds}ms)',
          sourceId: sourceId,
          fields: {...keyArgs, if (httpTrail.isNotEmpty) 'http': httpTrail},
          error: error,
          stack: stack,
        );
      }
      rethrow;
    }
  }

  /// Records invalid contract return data with bounded result structure.
  void recordValidationFailure(
    String method,
    Object? returned,
    SourceException error,
    StackTrace stack,
  ) {
    _log?.error(
      'source',
      '$method returned invalid data',
      sourceId: sourceId,
      fields: {'resultShape': _structure(returned)},
      error: error,
      stack: stack,
    );
  }

  /// Records source `oho.log` messages and host-level rejections/failures.
  Future<T> traceHostCall<T>(
    String method,
    Map<String, Object?> args,
    Future<T> Function() dispatch,
  ) async {
    final logger = _log;
    try {
      final result = await dispatch();
      if (logger != null && method == 'log') {
        final rawFields = args['fields'] is Map
            ? Map<String, Object?>.from(args['fields'] as Map)
            : null;
        rawFields?.remove('relatedOperation');
        rawFields?.remove('relatedSession');
        rawFields?.remove('relatedUnavailable');
        rawFields?.remove('related');
        logger.info(
          'source',
          '${args['message']}',
          sourceId: sourceId,
          fields: rawFields,
        );
      }
      return result;
    } catch (error, stack) {
      if (logger != null && !AppLog.isCancelled(error)) {
        if (method == 'http.request') {
          if (_httpRecorded[error] != true) {
            logger.warning(
              'http',
              'HTTP request rejected',
              sourceId: sourceId,
              fields: {'url': ?(args['url'] is String ? args['url'] : null)},
              error: error,
            );
          }
        } else {
          logger.warning(
            'source',
            'Host $method failed',
            sourceId: sourceId,
            fields: _hostFailureFields(method, args),
            error: error,
            stack: stack,
          );
        }
      }
      if (error is SourceException) rethrow;
      Error.throwWithStackTrace(
        SourceException('hostError', _errorMessage(error)),
        stack,
      );
    }
  }

  /// Traces HTTP requests: silent on success unless verbose, compact warning on failure.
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
    final watch = Stopwatch()..start();
    final trace = HttpRequestTrace._(
      initialUri: uri,
      responseType: responseType,
      credentialFlow: _isAuthentication(uri, body: body),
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
      final wrapped = const SourceException(
        'timeout',
        'HTTP request timed out',
      );
      _httpRecorded[wrapped] = true;
      throw wrapped;
    } on DioException catch (error, stack) {
      trace._responseHeaders = error.response?.headers.map;
      trace._failure = SourceException(
        'networkError',
        '${error.type.name}: ${error.message}',
      );
      trace._failureStack = stack;
      if (error.type == DioExceptionType.cancel) trace._outcome = 'cancelled';
      final wrapped = SourceException(
        error.type == DioExceptionType.cancel ? 'cancelled' : 'networkError',
        '${error.message}',
      );
      _httpRecorded[wrapped] = true;
      throw wrapped;
    } catch (error, stack) {
      trace._failure = error;
      trace._failureStack = stack;
      final wrapped = error is SourceException
          ? error
          : SourceException('hostError', _errorMessage(error));
      _httpRecorded[wrapped] = true;
      Error.throwWithStackTrace(wrapped, stack);
    } finally {
      if (logger != null) {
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
        final ms = watch.elapsedMilliseconds;
        final safeUrl = LogRedaction.redactUrl(uri.toString());
        final safeFinalUrl = LogRedaction.redactUrl(trace._finalUri.toString());
        final redirected = safeFinalUrl != safeUrl;
        final status = trace._httpStatus;
        final isSuccess = trace._outcome == 'completed' && (status ?? 0) < 400;
        final diagHeaders = _diagnosticHeaders(trace._responseHeaders);
        final responseSnippet =
            !trace._credentialFlow &&
                responseType != 'bytes' &&
                trace._responseText != null &&
                trace._responseText!.isNotEmpty
            ? LogValue.truncate(trace._responseText!, 2048)
            : null;
        if (isSuccess) {
          _recordRecentHttp({
            'method': method,
            'url': safeUrl,
            if (redirected) 'finalUrl': safeFinalUrl,
            'status': ?status,
            'ms': ms,
            'bytes': trace._responseBytes,
            if (diagHeaders.isNotEmpty) 'headers': diagHeaders,
            'response': ?(responseSnippet == null
                ? null
                : LogValue.truncate(responseSnippet, 512)),
          });
        }

        if (trace._outcome == 'cancelled') {
          if (logger.verbose) {
            logger.debug(
              'http',
              '$method $safeUrl cancelled (${ms}ms)',
              sourceId: sourceId,
            );
          }
        } else if (isSuccess) {
          if (logger.verbose) {
            logger.debug(
              'http',
              '$method $safeUrl -> $status (${ms}ms, ${_formatBytes(trace._responseBytes)})',
              sourceId: sourceId,
              fields: {if (redirected) 'finalUrl': safeFinalUrl},
            );
          }
        } else {
          final summary = status != null
              ? '$method $safeUrl -> HTTP $status (${ms}ms)'
              : trace._outcome == 'timeout'
              ? '$method $safeUrl timed out (${ms}ms)'
              : '$method $safeUrl failed (${ms}ms)';
          logger.warning(
            'http',
            summary,
            sourceId: sourceId,
            fields: {
              if (redirected) 'finalUrl': safeFinalUrl,
              if (diagHeaders.isNotEmpty) 'headers': diagHeaders,
              'response': ?responseSnippet,
              if (responseSnippet == null || !trace._responseComplete)
                'responseBytes': trace._responseBytes,
            },
            error: trace._failure,
            stack: trace._failureStack,
          );
        }
      }
    }
  }

  Map<String, Object?> _extractKeyArgs(
    String method,
    Map<String, Object?> args,
  ) {
    final descriptor = SourceMethod.tryByName(method);
    if (descriptor == null) return const {};
    final result = <String, Object?>{};
    for (final key in descriptor.argumentKeys) {
      if (!args.containsKey(key) || args[key] == null) continue;
      if (key == 'page' && args['page'] is int) {
        result['page'] = args['page'];
      } else if (key == 'pageIndex' && args['pageIndex'] is int) {
        result['pageIndex'] = args['pageIndex'];
      } else if (key == 'url' && args['url'] is String) {
        result['url'] = LogRedaction.redactUrl(args['url']! as String);
      } else if (args[key] is String || args[key] is num || args[key] is bool) {
        result[key] = args[key];
      } else if (key == 'filters' || key == 'target' || key == 'seek') {
        result[key] = args[key];
      }
    }
    if ((descriptor == SourceMethod.resolveImage ||
            descriptor == SourceMethod.onImageError) &&
        args['page'] is Map) {
      final page = args['page'] as Map;
      if (page['id'] != null) result['pageId'] = page['id'];
    }
    return result;
  }

  static Map<String, Object?> _compactResult(String method, Object? value) {
    if (value is Uint8List) return {'bytes': value.length};
    if (value is List) return {'count': value.length};
    if (value is! Map) return const {};
    return {
      if (value['items'] is List) 'count': (value['items'] as List).length,
      if (value['pages'] is List) 'pages': (value['pages'] as List).length,
      if (value['sections'] is List)
        'sections': (value['sections'] as List).length,
      if (method == 'getComic' && value['title'] is String)
        'title': value['title'],
      if ((method == 'getChapter' || method == 'getGallery') &&
          value['title'] is String)
        'title': value['title'],
    };
  }

  static Map<String, Object?> _hostFailureFields(
    String method,
    Map<String, Object?> args,
  ) => {
    if (method == 'html.select' && args['selector'] is String)
      'selector': LogValue.truncate(args['selector']! as String, 256),
    if (method.startsWith('store.') || method == 'settings.get') ...{
      if (args['key'] is String) 'key': args['key'],
      if (args['namespace'] is String) 'namespace': args['namespace'],
    },
    if ((method == 'webview.open' || method.startsWith('cookies.')) &&
        args['url'] is String)
      'url': args['url'],
  };

  static bool _isAuthentication(Uri uri, {Object? body}) =>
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

  static Map<String, Object?> _diagnosticHeaders(Map? values) {
    const allowed = {
      'content-type',
      'retry-after',
      'cf-ray',
      'location',
      'server',
    };
    if (values == null || values.isEmpty) return const {};
    final result = <String, Object?>{};
    for (final entry in values.entries) {
      final key = '${entry.key}'.toLowerCase();
      if (!allowed.contains(key)) continue;
      final value = entry.value;
      if (value is List && value.length == 1) {
        result[key] = '${value.first}';
      } else if (value is List && value.isNotEmpty) {
        result[key] = value.map((e) => '$e').join(', ');
      } else if (value != null) {
        result[key] = '$value';
      }
    }
    return result;
  }

  static Object _structure(Object? value) {
    var budget = 64;
    Object describe(Object? item, int depth) {
      if (--budget < 0 || depth >= 4) return '...';
      if (item == null) return 'null';
      if (item is Uint8List) return 'binary(${item.length})';
      if (item is String) return 'string(${item.length})';
      if (item is num) return 'number';
      if (item is bool) return 'boolean';
      if (item is Map) {
        return {
          for (final entry in item.entries.take(16))
            '${entry.key}': describe(entry.value, depth + 1),
          if (item.length > 16) '_more': item.length - 16,
        };
      }
      if (item is List) {
        return item.isEmpty
            ? 'array(0)'
            : ['array(${item.length})', describe(item.first, depth + 1)];
      }
      return item.runtimeType.toString();
    }

    return describe(value, 0);
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  static String _errorMessage(Object error) => switch (error) {
    SourceException() => error.message,
    FormatException() => '${error.message} (offset ${error.offset})',
    _ => '$error',
  };
}

/// Scoped handle passed into [SourceTelemetry.traceHttp].
final class HttpRequestTrace {
  HttpRequestTrace._({
    required Uri initialUri,
    required this._responseType,
    required this._credentialFlow,
  }) : _finalUri = initialUri;

  final String _responseType;
  bool _credentialFlow;
  Uri _finalUri;
  int? _httpStatus;
  String _outcome = 'failed';
  Object? _failure;
  StackTrace? _failureStack;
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
    _credentialFlow = _credentialFlow || SourceTelemetry._isAuthentication(to);
    _finalUri = to;
  }

  /// Streams response chunks under [maxBytes], retaining partial prefix on failure.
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
