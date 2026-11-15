import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:html/parser.dart' as html;
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/runtime/crypto.dart';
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
  }) {
    _crypto = _sharedCrypto ??= SourceCryptoHost();
    _cryptoUsers++;
    _http.interceptors.add(CookieManager(cookies));
  }
  final AppLog? log;
  final String? sourceReference;
  final String? sourceId;
  final String? sourceName;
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
  static const maxBodyBytes = 8 * 1024 * 1024;
  // Original chapter images can exceed the text/API response budget.
  static const maxBinaryBodyBytes = 64 * 1024 * 1024;

  Future<Object?> call(String method, Map<String, Object?> args) async {
    if (_closed) throw const SourceException('cancelled', 'Source host closed');
    final work = _dispatch(method, args);
    _pending.add(work);
    try {
      return await work;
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
        return read('settings', _key(args));
      case 'store.get' || 'store.set' || 'store.remove':
        final namespace = args['namespace'];
        if (namespace != 'state' && namespace != 'secret') {
          throw const SourceException(
            'unsupported',
            'Invalid storage namespace',
          );
        }
        final key = _key(args);
        if (method == 'store.get') return read(namespace as String, key);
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
        onLog?.call(
          message.substring(0, message.length > 4096 ? 4096 : message.length),
        );
        return null;
      default:
        throw SourceException('unsupported', 'Unknown host method: $method');
    }
  }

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
    log?.record(
      LogLevel.info,
      'http',
      'request_started',
      operation: operation,
      parent: parent,
      sourceId: sourceId,
      sourceName: sourceName,
      fields: {'method': method, 'url': uri.toString()},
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
          final location = response.headers.value('location');
          if (!{301, 302, 303, 307, 308}.contains(status) || location == null) {
            break;
          }
          await response.data!.stream.listen(null).cancel();
          if (redirects >= 5) {
            throw const SourceException('networkError', 'Too many redirects');
          }
          final next = _uri(current.resolve(location).toString());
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
            operation: operation,
            parent: parent,
            sourceId: sourceId,
            sourceName: sourceName,
            fields: {
              'url': current.toString(),
              'finalUrl': next.toString(),
              'status': status,
              'method': currentMethod,
            },
          );
          current = next;
          finalUri = next;
        }
        httpStatus = response.statusCode;
        final limit = type == 'bytes' ? maxBinaryBodyBytes : maxBodyBytes;
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.data!.stream) {
          if (bytes.length + chunk.length > limit) {
            throw const SourceException(
              'limitExceeded',
              'Response body too large',
            );
          }
          bytes.add(chunk);
        }
        final data = bytes.takeBytes();
        final text = type == 'bytes'
            ? null
            : utf8.decode(data, allowMalformed: true);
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
        error is SourceException ? error.message : '$error',
        stack: error is SourceException ? error.stack : null,
        diagnosticOperation: operation,
      );
    } finally {
      log?.record(
        outcome == 'cancelled' ||
                (outcome == 'completed' && (httpStatus ?? 0) < 400)
            ? LogLevel.info
            : LogLevel.warning,
        'http',
        'request_finished',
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
