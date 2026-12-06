import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/runtime/crypto.dart';
import 'package:oho/data/services/sources/runtime/html_query.dart';
import 'package:oho/data/services/sources/source_telemetry.dart';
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
    SourceTelemetry? telemetry,
  }) : _telemetry = telemetry ?? SourceTelemetry(null) {
    _crypto = _sharedCrypto ??= SourceCryptoHost();
    _cryptoUsers++;
    _http.interceptors.add(CookieManager(cookies));
  }
  final SourceTelemetry _telemetry;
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
  final _requestQueue = Queue<Completer<void>>();
  final _htmlCache = SourceHtmlCache();
  static const _maxConcurrentRequests = 8;
  static const _maxQueuedRequests = 64;
  static const maxBodyBytes = 8 * 1024 * 1024;
  // Original chapter images can exceed the text/API response budget.
  static const maxBinaryBodyBytes = 64 * 1024 * 1024;

  Future<Object?> call(String method, Map<String, Object?> args) async {
    if (_closed) throw const SourceException('cancelled', 'Source host closed');
    final work = _telemetry.traceHostCall(
      method,
      args,
      () => _dispatch(method, args),
    );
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
        return _htmlCache.select(args);
      case 'html.query':
        return _htmlCache.query(args);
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
        if (method == 'store.get') {
          return read(namespace as String, key);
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
        onLog?.call('${args['message']}');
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

  Future<void> _acquireRequestSlot() async {
    if (_requests < _maxConcurrentRequests) {
      _requests++;
      return;
    }
    if (_requestQueue.length >= _maxQueuedRequests) {
      throw const SourceException('busy', 'Too many HTTP requests');
    }
    final waiter = Completer<void>();
    _requestQueue.add(waiter);
    await waiter.future;
    if (_closed) {
      _releaseRequestSlot();
      throw const SourceException('cancelled', 'Source host closed');
    }
  }

  void _releaseRequestSlot() {
    while (_requestQueue.isNotEmpty) {
      final next = _requestQueue.removeFirst();
      if (!next.isCompleted) {
        next.complete();
        return;
      }
    }
    _requests--;
  }

  Future<Object?> _request(Map<String, Object?> args) async {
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
    await _acquireRequestSlot();
    try {
      return await _telemetry.traceHttp(
        uri: uri,
        method: method,
        headers: headers,
        body: body,
        responseType: type,
        timeoutMs: timeoutMs,
        execute: (trace) async {
          var current = uri;
          var currentMethod = method;
          Object? currentBody = body;
          late Response<ResponseBody> response;
          final timeout = Duration(milliseconds: timeoutMs);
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
                receiveTimeout: timeout,
                sendTimeout: timeout,
              ),
            );
            final status = response.statusCode;
            trace.recordResponseMeta(
              status: status,
              sentHeaders: response.requestOptions.headers,
              responseHeaders: response.headers.map,
            );
            final location = response.headers.value('location');
            if (!{301, 302, 303, 307, 308}.contains(status) ||
                location == null) {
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
            trace.recordRedirect(
              from: current,
              to: next,
              status: status!,
              method: response.requestOptions.method,
              nextMethod: currentMethod,
              sentHeaders: response.requestOptions.headers,
              responseHeaders: response.headers.map,
            );
            current = next;
          }
          final limit = type == 'bytes' ? maxBinaryBodyBytes : maxBodyBytes;
          final captured = await trace.captureBodyStream(
            response.data!.stream,
            maxBytes: limit,
          );
          final responseBody = type == 'bytes'
              ? captured.bytes
              : type == 'json'
              ? jsonDecode(captured.text!)
              : captured.text;
          return {
            'status': response.statusCode,
            'url': response.realUri.toString(),
            'headers': response.headers.map,
            'body': responseBody,
          };
        },
      );
    } finally {
      cancel.cancel('Request finished');
      _releaseRequestSlot();
    }
  }

  void cancelInteraction() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    while (_requestQueue.isNotEmpty) {
      final next = _requestQueue.removeFirst();
      if (!next.isCompleted) next.complete();
    }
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
