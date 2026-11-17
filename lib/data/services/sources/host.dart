import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:html/parser.dart' as html;
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/data/services/sources/runtime/crypto.dart';
import 'package:oho/data/services/sources/source_diagnostics.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

typedef SourceReadValue = Future<Object?> Function(
  String namespace,
  String key,
);
typedef SourceWriteValue = Future<void> Function(
  String namespace,
  String key,
  Object? value,
);

typedef SourceInteraction = Future<Object?> Function(
  String sourceId,
  Map<String, Object?> args,
  Future<void> cancelled,
);

/// Optional native capabilities are injected here, never into the JS engine.
class SourceHost {
  SourceHost({
    required this.read,
    required this.write,
    required this.cookies,
    this.interact,
    this.composeImage,
    this.onLog,
    this.log,
    this.sourceReference,
    this.sourceId,
    this.sourceName,
    this.isSecretSetting,
  }) {
    _crypto = _sharedCrypto ??= SourceCryptoHost();
    _cryptoUsers++;
    _http.interceptors.add(CookieManager(cookies));
  }
  final AppLog? log;
  final String? sourceReference;
  final String? sourceId;
  final String? sourceName;
  final bool Function(String key)? isSecretSetting;
  final SourceReadValue read;
  final SourceWriteValue write;
  final CookieJar cookies;
  final SourceInteraction? interact;
  final SourceHostCall? composeImage;
  final void Function(String)? onLog;
  static SourceCryptoHost? _sharedCrypto;
  static int _cryptoUsers = 0;
  late final SourceCryptoHost _crypto;
  final _http = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 20),
      validateStatus: (_) => true,
    ),
  );
  bool _closed = false;
  final _cancelled = Completer<void>();
  final _pending = <Future<Object?>>{};
  Future<void>? _closing;
  int _requests = 0;
  final _loggedSettings = <String, String>{};
  static const maxBodyBytes = 8 * 1024 * 1024;
  // Original chapter images can exceed the text/API response budget.
  static const maxBinaryBodyBytes = 64 * 1024 * 1024;

  Future<Object?> call(String method, Map<String, Object?> args) async {
    if (_closed) throw const SourceException('cancelled', 'Source host closed');
    if (args['namespace'] == 'secret') log?.secret(args['value']);
    if (method == 'http.request' && args['headers'] is Map) {
      _protectHeaders(args['headers'] as Map);
    }
    final work = _dispatch(method, args);
    _pending.add(work);
    try {
      return await work;
    } catch (error, stack) {
      // Describe invalid inputs without dumping credentials, HTML or crypto data.
      // The error carries its causal ID back through JS.
      if (log != null &&
          !(error is SourceException && error.diagnosticOperation != null)) {
        final operation = log!.newOperation();
        final cancelled = error is SourceException && error.code == 'cancelled';
        log!.record(
          cancelled ? LogLevel.info : LogLevel.warning,
          method == 'http.request' ? 'http' : 'source',
          method == 'http.request' ? 'request_rejected' : 'host_call_failed',
          policy: cancelled ? LogPolicy.diagnostic : null,
          operation: operation,
          parent: log!.currentOperation,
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
                  : SourceDiagnostics.structure(args['url']),
            ...SourceDiagnostics.hostFailure(method, args),
            if (method == 'http.request') ...{
              'requestHeaders': SourceDiagnostics.headers(
                args['headers'] is Map ? args['headers'] as Map : null,
              ),
              'requestBody':
                  SourceDiagnostics.authentication(
                    Uri.tryParse('${args['url']}') ?? Uri(),
                    log!.context,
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
    } finally {
      _pending.remove(work);
    }
  }

  Future<Object?> _dispatch(String method, Map<String, Object?> args) async {
    switch (method) {
      case 'http.request':
        return _request(args);
      case 'html.select':
        final text = sourceString(args['html'], 'html');
        if (utf8.encode(text).length > maxBodyBytes) {
          throw const SourceException('limitExceeded', 'HTML too large');
        }
        final selector = sourceString(args['selector'], 'selector');
        return html
            .parse(text)
            .querySelectorAll(selector)
            .take(10000)
            .map(
              (element) => {
                'text': element.text,
                'html': element.innerHtml,
                'attributes': {
                  for (final entry in element.attributes.entries)
                    '${entry.key}': entry.value,
                },
              },
            )
            .toList();
      case 'settings.get':
        final key = _key(args);
        final value = await read('settings', key);
        final diagnosticValue = isSecretSetting?.call(key) == true
            ? log?.secret(value) ?? '[REDACTED]'
            : value;
        final encoded = jsonEncode(diagnosticValue);
        if (_loggedSettings[key] != encoded) {
          _loggedSettings[key] = encoded;
          log?.record(
            LogLevel.info,
            'source',
            'configuration',
            sourceId: sourceId,
            sourceName: sourceName,
            fields: {'key': key, 'value': diagnosticValue},
          );
        }
        return value;
      case 'store.get' || 'store.set' || 'store.remove':
        final namespace = args['namespace'];
        if (namespace != 'state' && namespace != 'secret') {
          throw const SourceException(
            'unsupported',
            'Invalid storage namespace',
          );
        }
        final key = _key(args);
        if (method == 'store.get') {
          final value = await read(namespace as String, key);
          if (namespace == 'secret') log?.secret(value);
          return value;
        }
        final value = method == 'store.remove' ? null : args['value'];
        if (value != null &&
            utf8.encode(jsonEncode(value)).length > 256 * 1024) {
          throw const SourceException(
            'limitExceeded',
            'Stored value too large',
          );
        }
        await write(namespace as String, key, value);
        return null;
      case 'cookies.get':
        return (await cookies.loadForRequest(_uri(args['url'])))
            .map(
              (cookie) => {
                'name': cookie.name,
                'value': cookie.value,
                'domain': cookie.domain,
                'path': cookie.path,
                'secure': cookie.secure,
                'httpOnly': cookie.httpOnly,
                if (cookie.expires != null)
                  'expires': cookie.expires!.toUtc().toIso8601String(),
              },
            )
            .toList();
      case 'cookies.set':
        final uri = _uri(args['url']);
        final values = args['cookies'];
        if (values is! List) {
          throw const SourceException(
            'invalidData',
            'cookies must be an array',
          );
        }
        final parsed = <Cookie>[];
        for (final value in values) {
          final data = sourceObject(value, 'cookie');
          final cookie =
              Cookie(
                  sourceString(data['name'], 'cookie.name'),
                  data['value'] as String? ?? '',
                )
                ..path = data['path'] as String? ?? '/'
                ..secure = data['secure'] == true
                ..httpOnly = data['httpOnly'] == true;
          final domain = data['domain'] as String?;
          if (domain != null) {
            final normalized = domain.startsWith('.')
                ? domain.substring(1)
                : domain;
            if (uri.host != normalized && !uri.host.endsWith('.$normalized')) {
              throw const SourceException(
                'invalidData',
                'Cookie domain does not match URL',
              );
            }
            cookie.domain = domain;
          }
          if (data['expires'] != null) {
            cookie.expires = DateTime.parse(data['expires']! as String);
          }
          parsed.add(cookie);
        }
        await cookies.saveFromResponse(uri, parsed);
        return null;
      case 'cookies.clear':
        await cookies.deleteAll();
        return null;
      case 'webview.open':
        _uri(args['url']);
        for (final key in ['title', 'completionScript']) {
          if (args[key] != null && args[key] is! String) {
            throw SourceException('invalidData', '$key must be a string');
          }
        }
        if (utf8.encode(jsonEncode(args)).length > 256 * 1024) {
          throw const SourceException(
            'limitExceeded',
            'WebView options too large',
          );
        }
        if (interact == null) {
          throw const SourceException(
            'unsupported',
            'WebView host is not connected',
          );
        }
        return interact!(method, args, _cancelled.future);
      case 'crypto.md5' ||
          'crypto.sha256' ||
          'crypto.hmacSha256' ||
          'crypto.aesEcbDecrypt' ||
          'crypto.encode' ||
          'crypto.decode':
        return _crypto.call(method, args);
      case 'image.info' || 'image.compose':
        if (composeImage == null) {
          throw const SourceException(
            'unsupported',
            'Image composition host is not connected',
          );
        }
        return composeImage!(method, args);
      case 'log':
        final message = '${args['message']}';
        log?.record(
          LogLevel.info,
          'source',
          'script_message',
          policy: LogPolicy.diagnostic,
          sourceId: sourceId,
          sourceName: sourceName,
          reference: sourceReference,
          message: message,
          fields: args['fields'] is Map
              ? Map<String, Object?>.from(args['fields'] as Map)
              : const {},
        );
        onLog?.call(message);
        return null;
      default:
        throw SourceException('unsupported', 'Unknown host method: $method');
    }
  }

  // Remember transport credentials before logging bodies that may echo them
  // under arbitrary field names. Never include the original headers in logs.
  void _protectHeaders(Map? headers) {
    final logger = log;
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

  static String _errorMessage(Object error) => switch (error) {
    SourceException() => error.message,
    FormatException() => '${error.message} (offset ${error.offset})',
    _ => '$error',
  };

  String _key(Map<String, Object?> args) {
    final key = sourceString(args['key'], 'key');
    if (key.length > 128) {
      throw const SourceException('invalidData', 'Storage key too long');
    }
    return key;
  }

  Uri _uri(Object? value) {
    final uri = Uri.tryParse(sourceString(value, 'url'));
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const SourceException(
        'invalidData',
        'Expected HTTP(S) URL without credentials',
      );
    }
    return uri;
  }

  Future<Object?> _request(Map<String, Object?> args) async {
    if (_requests >= 8) {
      throw const SourceException('busy', 'Too many HTTP requests');
    }
    final uri = _uri(args['url']);
    final method = args['method'] as String? ?? 'GET';
    if (!{
      'GET',
      'POST',
      'PUT',
      'PATCH',
      'DELETE',
      'HEAD',
      'OPTIONS',
    }.contains(method)) {
      throw const SourceException('invalidData', 'Invalid HTTP method');
    }
    final type = args['responseType'] as String? ?? 'text';
    if (!{'text', 'json', 'bytes'}.contains(type)) {
      throw const SourceException('invalidData', 'Invalid responseType');
    }
    final headers = args['headers'] == null
        ? <String, Object?>{}
        : sourceObject(args['headers'], 'headers');
    if (headers.values.any((value) => value is! String)) {
      throw const SourceException(
        'invalidData',
        'Header values must be strings',
      );
    }
    final body = args['body'];
    if (body != null) {
      final size = body is Uint8List
          ? body.length
          : utf8.encode(body is String ? body : jsonEncode(body)).length;
      if (size > maxBodyBytes) {
        throw const SourceException('limitExceeded', 'Request body too large');
      }
    }
    final timeoutMs = args['timeoutMs'] ?? 25000;
    if (timeoutMs is! int || timeoutMs < 1 || timeoutMs > 25000) {
      throw const SourceException('invalidData', 'Invalid HTTP timeoutMs');
    }
    final cancel = CancelToken();
    final operation = log?.newOperation();
    final parent = log?.currentOperation;
    final watch = Stopwatch()..start();
    int? httpStatus;
    var outcome = 'failed';
    var finalUri = uri;
    Object? failure;
    StackTrace? failureStack;
    Map<String, dynamic>? responseHeaders;
    Map<String, dynamic>? sentHeaders;
    String? responseText;
    var credentialFlow = SourceDiagnostics.authentication(
      uri,
      log?.context ?? const {},
      body: body,
    );
    BytesBuilder? responseBuffer;
    var responseComplete = false;
    var responseBytes = 0;
    log?.record(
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
        'requestHeaders': SourceDiagnostics.headers(headers),
        ...SourceDiagnostics.authPresence(headers),
        'responseType': type,
        'timeoutMs': timeoutMs,
        if (parent == null)
          'attribution': 'Source did not provide an operation context',
      },
    );
    _requests++;
    try {
      return await (() async {
        var current = uri;
        var currentMethod = method;
        Object? currentBody = body;
        late Response<ResponseBody> response;
        for (var redirects = 0; ; redirects++) {
          response = await _http.requestUri<ResponseBody>(
            current,
            data: currentBody,
            cancelToken: cancel,
            options: Options(
              method: currentMethod,
              headers: Map<String, Object?>.of(headers),
              responseType: ResponseType.stream,
              followRedirects: false,
            ),
          );
          final status = response.statusCode;
          httpStatus = status;
          sentHeaders = response.requestOptions.headers;
          responseHeaders = response.headers.map;
          final location = response.headers.value('location');
          if (!{301, 302, 303, 307, 308}.contains(status) || location == null) {
            break;
          }
          await response.data!.stream.listen(null).cancel();
          if (redirects >= 5) {
            throw const SourceException('networkError', 'Too many redirects');
          }
          final next = _uri(current.resolve(location).toString());
          credentialFlow =
              credentialFlow ||
              SourceDiagnostics.authentication(next, log?.context ?? const {});
          if (current.origin != next.origin) {
            headers.removeWhere(
              (key, _) => {
                'authorization',
                'cookie',
                'proxy-authorization',
              }.contains(key.toLowerCase()),
            );
          }
          if ((status == 303 && currentMethod != 'HEAD') ||
              ({301, 302}.contains(status) && currentMethod == 'POST')) {
            currentMethod = 'GET';
            currentBody = null;
            headers.removeWhere(
              (key, _) => {
                'content-type',
                'content-length',
              }.contains(key.toLowerCase()),
            );
          }
          log?.record(
            LogLevel.info,
            'http',
            'redirect',
            policy: LogPolicy.diagnostic,
            operation: operation,
            parent: parent,
            sourceId: sourceId,
            sourceName: sourceName,
            fields: {
              'url': current.toString(),
              'finalUrl': next.toString(),
              'status': status,
              'method': response.requestOptions.method,
              'nextMethod': currentMethod,
              'requestHeaders': SourceDiagnostics.headers(sentHeaders),
              ...SourceDiagnostics.authPresence(sentHeaders),
              'responseHeaders': SourceDiagnostics.headers(
                responseHeaders,
                response: true,
              ),
            },
          );
          current = next;
          finalUri = next;
        }
        httpStatus = response.statusCode;
        final limit = type == 'bytes' ? maxBinaryBodyBytes : maxBodyBytes;
        final bytes = BytesBuilder(copy: false);
        responseBuffer = bytes;
        await for (final chunk in response.data!.stream) {
          if (bytes.length + chunk.length > limit) {
            throw const SourceException(
              'limitExceeded',
              'Response body too large',
            );
          }
          bytes.add(chunk);
          responseBytes = bytes.length;
        }
        final data = bytes.takeBytes();
        responseComplete = true;
        final text = type == 'bytes'
            ? null
            : utf8.decode(data, allowMalformed: true);
        responseText = text;
        final responseBody = type == 'bytes'
            ? data
            : type == 'json'
            ? jsonDecode(text!)
            : text;
        outcome = 'completed';
        return {
          'status': response.statusCode,
          'url': response.realUri.toString(),
          'headers': response.headers.map,
          'body': responseBody,
        };
      })().timeout(Duration(milliseconds: timeoutMs));
    } on TimeoutException catch (error, stack) {
      failure = error;
      failureStack = stack;
      outcome = 'timeout';
      throw SourceException(
        'timeout',
        'HTTP request timed out',
        diagnosticOperation: operation,
      );
    } on DioException catch (error, stack) {
      sentHeaders = error.requestOptions.headers;
      responseHeaders = error.response?.headers.map;
      failure = SourceException(
        'networkError',
        '${error.type.name}: ${error.message}',
      );
      failureStack = stack;
      if (error.type == DioExceptionType.cancel) outcome = 'cancelled';
      throw SourceException(
        error.type == DioExceptionType.cancel ? 'cancelled' : 'networkError',
        '${error.message}',
        diagnosticOperation: operation,
      );
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
      throw SourceException(
        error is SourceException ? error.code : 'hostError',
        _errorMessage(error),
        stack: error is SourceException ? error.stack : null,
        diagnosticOperation: operation,
      );
    } finally {
      if (!responseComplete && responseBytes > 0 && responseBuffer != null) {
        responseText = type == 'bytes'
            ? null
            : utf8.decode(responseBuffer!.toBytes(), allowMalformed: true);
      }
      _protectHeaders(sentHeaders ?? headers);
      _protectHeaders(responseHeaders);
      log?.record(
        outcome == 'cancelled' ||
                (outcome == 'completed' && (httpStatus ?? 0) < 400)
            ? LogLevel.info
            : LogLevel.warning,
        'http',
        'request_finished',
        policy:
            outcome == 'cancelled' ||
                (outcome == 'completed' && (httpStatus ?? 0) < 400)
            ? LogPolicy.diagnostic
            : null,
        operation: operation,
        parent: parent,
        reference: sourceReference,
        sourceId: sourceId,
        sourceName: sourceName,
        error: failure,
        stack: failureStack,
        fields: {
          'url': uri.toString(),
          'finalUrl': finalUri.toString(),
          'method': method,
          'state': outcome,
          'status': httpStatus,
          'durationMs': watch.elapsedMilliseconds,
          'requestHeaders': SourceDiagnostics.headers(sentHeaders ?? headers),
          ...SourceDiagnostics.authPresence(sentHeaders ?? headers),
          'responseHeaders': SourceDiagnostics.headers(
            responseHeaders,
            response: true,
          ),
          'requestBody': credentialFlow
              ? {'omitted': 'Authentication payload'}
              : body,
          'responseBody': credentialFlow
              ? {'omitted': 'Authentication payload'}
              : type == 'bytes'
              ? {'omitted': 'Binary payload'}
              : responseText,
          'responseBytes': responseBytes,
          if (!responseComplete && responseBytes > 0)
            'responseIncomplete': true,
        },
      );
      cancel.cancel('Request finished');
      _requests--;
    }
  }

  void cancelInteraction() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    cancelInteraction();
    _http.close(force: true);
    await Future.wait(
      _pending.map((work) async {
        try {
          await work;
        } catch (_) {
          /* Delivered to the original caller. */
        }
      }),
    );
    if (--_cryptoUsers == 0) {
      _sharedCrypto = null;
      await _crypto.close();
    }
  }
}
