import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as html;
import 'package:oho/data/services/logging/redaction.dart';

/// Selects evidence needed to reproduce source failures, never raw payload dumps.
abstract final class SourceDiagnostics {
  static const _pagination = {'page', 'cursor', 'seek'};
  static const _image = {'comicId', 'chapterId', 'pageIndex'};
  static const _arguments = <String, Set<String>>{
    'search': {'query', 'filters', ..._pagination},
    'getList': {'target', 'filters', ..._pagination},
    'getComic': {'comicId'},
    'getRecommendations': {'comicId'},
    'getChapter': {'comicId', 'chapterId'},
    'getGallery': {'comicId'},
    'getThumbnails': {'comicId', ..._pagination},
    'resolveImage': _image,
    'onImageError': {..._image, 'attempt'},
    'resolveCover': {'url'},
    'getComments': {'comicId', 'page'},
    'getCommentReplies': {'comicId', 'commentId', 'page'},
    'getFavoriteComics': {'folderId', ..._pagination},
    'getFavoriteStates': {'comicIds'},
    'setFavorite': {'comicId', 'folderId'},
    'setLike': {'comicId', 'isLiked'},
    'createFavoriteFolder': {'name'},
    'renameFavoriteFolder': {'folderId', 'name'},
    'deleteFavoriteFolder': {'folderId'},
    'addFavorite': {'comicIds', 'folderId'},
    'removeFavorite': {'comicIds', 'folderId'},
    'removeFavoriteRecords': {'favoriteIds', 'folderId'},
    'getListFilters': {'target'},
    'resolveInput': {'input'},
    'formatTagQuery': {'namespace', 'name'},
    'onAction': {'key'},
    'onSettingChanged': {'key'},
  };
  static const _businessParameters = {
    'q',
    'query',
    'keyword',
    'search',
    'page',
    'pageIndex',
    'offset',
    'limit',
    'cursor',
    'seek',
    'filters',
    'sort',
    'order',
    'category',
    'tag',
    'id',
    'comicId',
    'chapterId',
    'folderId',
    'commentId',
  };

  static Map<String, Object?> arguments(
    String method,
    Map<String, Object?> args,
  ) => {
    for (final key in _arguments[method] ?? const <String>{})
      if (args.containsKey(key)) key: _business(args[key]),
    if ({'resolveImage', 'onImageError'}.contains(method) &&
        args['page'] is Map)
      'page': {
        for (final key in ['id', 'url', 'width', 'height'])
          if ((args['page'] as Map).containsKey(key))
            key: _business((args['page'] as Map)[key]),
      },
    if (method == 'transformImage') ...{
      'inputStructure': structure(args['bytes']),
      'transformStructure': structure(args['context']),
    },
  };

  static Map<String, Object?> result(String method, Object? value) {
    if ({'onAction', 'onSettingChanged'}.contains(method)) return {};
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
      if (method == 'getComic' && value['id'] is String)
        'returnedComicId': value['id'],
      if ({'getChapter', 'getGallery'}.contains(method) &&
          value['id'] is String)
        'returnedChapterId': value['id'],
      if ({
        'resolveImage',
        'resolveCover',
        'onImageError',
      }.contains(method)) ...{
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
      return structure(item);
    }

    return select(value, 0);
  }

  static Map<String, Object?> hostFailure(
    String method,
    Map<String, Object?> args,
  ) => {
    'inputStructure': structure(args),
    if (method == 'html.select' && args['selector'] is String)
      'selector': _clip(args['selector']! as String, 512),
    if (method.startsWith('store.') || method == 'settings.get') ...{
      'key': args['key'] is String
          ? _clip(args['key']! as String, 512)
          : structure(args['key']),
      'namespace': args['namespace'] is String
          ? _clip(args['namespace']! as String, 64)
          : structure(args['namespace']),
    },
    if (method == 'webview.open' || method.startsWith('cookies.'))
      'url': args['url'] is String ? args['url'] : structure(args['url']),
  };

  static bool authentication(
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

  static Map<String, Object?> headers(Map? values, {bool response = false}) {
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
              : structure(entry.value),
    };
  }

  static Map<String, Object?> authPresence(Map? values) {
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

  static Map<String, Object?> requestBody(
    Object? body, {
    required bool authentication,
  }) {
    if (body == null) return {'kind': 'none'};
    if (authentication) return {'omitted': 'Authentication payload'};
    Object? value = body;
    if (body is String) {
      try {
        value = jsonDecode(body);
      } on FormatException {
        // Only parse form-like bodies; arbitrary request text is never retained.
        if (body.contains('=') && !body.contains('<')) {
          try {
            value = Uri.splitQueryString(body);
          } on FormatException {
            value = null;
          }
        }
      }
    }
    return {
      'structure': structure(value),
      if (value is Map)
        'parameters': {
          for (final key in _businessParameters)
            if (value.containsKey(key)) key: _business(value[key]),
        },
    };
  }

  /// Describes field names/types/counts without retaining scalar payload values.
  static Object structure(Object? value) {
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

  static Map<String, Object?> response({
    required String? text,
    required Object? value,
    required String? contentType,
    required int? status,
    required bool authentication,
    FormatException? parseError,
  }) {
    if (authentication) return {'omitted': 'Authentication payload'};
    if (text == null) {
      return {'kind': status == null ? 'unavailable' : 'binary'};
    }
    final trimmed = text.trimLeft();
    final isHtml =
        contentType?.contains('text/html') == true ||
        RegExp(
          r'^<(?:!doctype|html|head|body)\b',
          caseSensitive: false,
        ).hasMatch(trimmed);
    if (isHtml) {
      final sample = text.substring(0, text.length.clamp(0, 64 * 1024));
      final document = html.parse(sample);
      return {
        'kind': 'html',
        'title': _clip(document.querySelector('title')?.text ?? '', 256),
        'loginForm': document.querySelector('input[type="password"]') != null,
        'challengePage': RegExp(
          r'captcha|cf-chl-|challenge-platform|verify you are human',
          caseSensitive: false,
        ).hasMatch(sample),
        ..._errorIndicators(sample),
        if (text.length > sample.length) 'sampledCharacters': sample.length,
      };
    }
    Object? decoded = value;
    var decodedJson = value is! String && parseError == null;
    if (decoded is String &&
        parseError == null &&
        (contentType?.contains('json') == true ||
            trimmed.startsWith('{') ||
            trimmed.startsWith('['))) {
      try {
        decoded = jsonDecode(text);
        decodedJson = true;
      } on FormatException catch (error) {
        parseError = error;
      }
    }
    if (decoded is Map || decoded is List || decodedJson) {
      return {
        'kind': 'json',
        'structure': structure(decoded),
        if (decoded is Map) ..._serverError(decoded, status),
      };
    }
    return {
      'kind': 'text',
      'characters': text.length,
      ..._errorIndicators(text.substring(0, text.length.clamp(0, 64 * 1024))),
      if (parseError != null) ...{
        'parseError': parseError.message,
        'errorOffset': parseError.offset,
        if (trimmed.startsWith('{') || trimmed.startsWith('['))
          'syntaxExcerpt': _syntaxExcerpt(text, parseError.offset ?? 0),
      },
    };
  }

  static Map<String, Object?> _errorIndicators(String text) => {
    if (RegExp(
      r'access denied|forbidden|ip.{0,40}blocked',
      caseSensitive: false,
    ).hasMatch(text))
      'accessDenied': true,
    if (RegExp(
      r'rate.?limit|too many requests',
      caseSensitive: false,
    ).hasMatch(text))
      'rateLimited': true,
  };

  static Map<String, Object?> _serverError(Map value, int? status) {
    final code = value['code'] ?? value['status'];
    final failed =
        (status ?? 0) >= 400 ||
        value['success'] == false ||
        value['error'] != null && value['error'] != false ||
        code != null &&
            !{0, 200, '0', '200', 'ok', 'success', true}.contains(code);
    final details = {
      if (code is num || code is String || code is bool)
        'serverStatus': _business(code),
    };
    if (!failed) return details;
    final error = value['error'];
    return {
      ...details,
      'serverError': {
        for (final object in [value, if (error is Map) error])
          for (final key in [
            'code',
            'errorCode',
            'message',
            'msg',
            'reason',
            'detail',
          ])
            if (object[key] is String ||
                object[key] is num ||
                object[key] is bool)
              key: object[key] is String
                  ? _clip(object[key] as String, 512)
                  : object[key],
        if (error is String) 'error': _clip(error, 512),
      },
    };
  }

  // Preserve JSON syntax around an error, but not string/numeric payload values.
  static Map<String, Object?> _syntaxExcerpt(String text, int offset) {
    final start = (offset - 80).clamp(0, text.length);
    final end = (offset + 80).clamp(start, text.length);
    final prefix = text.substring(0, end);
    final masked = prefix.replaceAllMapped(
      RegExp(
        r'''"(?:\\.|[^"\\])*(?:"|$)|'(?:\\.|[^'\\])*(?:'|$)|[^\s{}\[\]:,."'\\]+''',
      ),
      (match) {
        final token = match[0]!;
        if (token.startsWith('"') || token.startsWith("'")) {
          final isKey = prefix.substring(match.end).trimLeft().startsWith(':');
          if (isKey) return token;
          final closed = token.length > 1 && token.endsWith(token[0]);
          return '${token[0]}${'*' * (token.length - (closed ? 2 : 1))}${closed ? token[0] : ''}';
        }
        return '?' * token.length;
      },
    );
    return {'start': start, 'end': end, 'text': masked.substring(start, end)};
  }

  static String _clip(String value, int limit) =>
      value.length <= limit ? value : '${value.substring(0, limit)}[truncated]';
}
