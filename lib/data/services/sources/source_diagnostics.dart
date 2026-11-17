import 'dart:typed_data';

import 'package:oho/data/services/logging/redaction.dart';

/// Selects source-call metadata and safe HTTP headers. HTTP bodies are captured
/// directly by the host and sanitized by the logger.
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

  static String _clip(String value, int limit) =>
      value.length <= limit ? value : '${value.substring(0, limit)}[truncated]';
}
