import 'dart:typed_data';

/// Stateless, targeted credential redaction without global substring learning.
abstract final class LogRedaction {
  static const marker = '[REDACTED]';

  static String _normalize(String key) =>
      key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  static const _sensitiveHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-auth-token',
    'x-csrf-token',
    'x-xsrf-token',
  };

  static const _sensitiveFields = {
    'password',
    'passwd',
    'pwd',
    'passphrase',
    'apikey',
    'apisecret',
    'accesstoken',
    'refreshtoken',
    'idtoken',
    'authtoken',
    'bearertoken',
    'clientsecret',
    'privatekey',
    'secret',
    'secrets',
    'secretaccesskey',
    'authorization',
    'proxyauthorization',
    'cookie',
    'cookies',
    'setcookie',
    'credential',
    'credentials',
    'jwt',
  };

  static final _sensitiveFieldPattern = RegExp(
    r'password|passwd|passphrase|apikey|apisecret|clientsecret|privatekey|accesstoken|refreshtoken|secretkey',
  );

  static const _sensitiveUrlParams = {
    'password',
    'passwd',
    'apikey',
    'accesstoken',
    'refreshtoken',
    'clientsecret',
  };

  static final _pemKeyPattern = RegExp(
    r'-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----[\s\S]*?-----END (?:[A-Z]+ )?PRIVATE KEY-----',
  );

  static final _authSchemePattern = RegExp(
    r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );

  static final _headerLinePattern = RegExp(
    r'\b(authorization|proxy-authorization|cookie|set-cookie)\s*:\s*[^\r\n]+',
    caseSensitive: false,
  );

  static final _urlPattern = RegExp(
    r'''https?://[^\s<>"']+''',
    caseSensitive: false,
  );

  static final _inlineCredentialPattern = RegExp(
    r'''(["']?)(password|passwd|passphrase|api_key|apiKey|access_token|accessToken|refresh_token|refreshToken|client_secret|clientSecret|private_key|privateKey)\1\s*[:=]\s*(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s,;&}\]\r\n]+)''',
  );

  static bool isSensitiveHeader(String name) =>
      _sensitiveHeaders.contains(name.toLowerCase());

  static bool isSensitiveField(String key) {
    final normalized = _normalize(key);
    return _sensitiveFields.contains(normalized) ||
        _sensitiveFieldPattern.hasMatch(normalized);
  }

  /// Strips URL userInfo and only redacts explicit credential query/fragment
  /// params, preserving host, path, and ordinary params (sig/token/session).
  static String redactUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return value;
    var result = uri.userInfo.isNotEmpty
        ? uri.replace(userInfo: '').toString()
        : value;

    String redactParams(String raw) => raw
        .split('&')
        .map((part) {
          final sep = part.indexOf('=');
          if (sep < 0) return part;
          final rawKey = part.substring(0, sep);
          String decodedKey;
          try {
            decodedKey = Uri.decodeQueryComponent(rawKey);
          } on FormatException {
            decodedKey = rawKey;
          }
          if (_sensitiveUrlParams.contains(_normalize(decodedKey))) {
            return '$rawKey=$marker';
          }
          return part;
        })
        .join('&');

    if (uri.hasQuery) {
      result = result.replaceFirst(
        '?${uri.query}',
        '?${redactParams(uri.query)}',
      );
    }
    if (uri.hasFragment) {
      result = result.replaceFirst(
        '#${uri.fragment}',
        '#${redactParams(uri.fragment)}',
      );
    }
    return result;
  }

  static String redactText(String value) {
    if (value.isEmpty) return value;
    var result = value.replaceAll(_pemKeyPattern, marker);
    result = result.replaceAllMapped(
      _authSchemePattern,
      (m) => '${m[1]} $marker',
    );
    result = result.replaceAllMapped(
      _headerLinePattern,
      (m) => '${m[1]}: $marker',
    );

    final urls = <String>[];
    result = result.replaceAllMapped(_urlPattern, (m) {
      urls.add(redactUrl(m[0]!));
      return '\u0001URL${urls.length - 1}\u0002';
    });

    result = result.replaceAllMapped(_inlineCredentialPattern, (m) {
      if (m[0]!.contains(marker)) return m[0]!;
      return '${m[1]}${m[2]}${m[1]}: "$marker"';
    });

    for (var i = 0; i < urls.length; i++) {
      result = result.replaceAll('\u0001URL$i\u0002', urls[i]);
    }
    return result;
  }

  static Object? redactValue(Object? value, {int depth = 0}) {
    if (value == null || value is bool) return value;
    if (value is num) return value.isFinite ? value : value.toString();
    if (value is Uint8List) return '<binary ${value.length} bytes>';
    if (value is String) return redactText(value);
    if (depth >= 8) return '<max depth>';
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          '${entry.key}': _redactMapEntry('${entry.key}', entry.value, depth),
      };
    }
    if (value is Iterable) {
      return [for (final item in value) redactValue(item, depth: depth + 1)];
    }
    return redactText(value.toString());
  }

  static Object? _redactMapEntry(String key, Object? value, int depth) {
    if (isSensitiveField(key)) return marker;
    if ((key == 'url' || key == 'finalUrl') && value is String) {
      return redactUrl(value);
    }
    return redactValue(value, depth: depth + 1);
  }
}
