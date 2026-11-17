import 'dart:convert';

/// Removes authentication material, not browsing history, before any log sink.
class LogRedaction {
  static const marker = '[REDACTED]';
  final _secrets = <String>{};
  int _secretUnits = 0;
  int _secretNodes = 0;
  int _scanNodes = 0;
  bool exhausted = false;

  static String _normalize(String key) =>
      key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  static bool sensitive(String key) {
    final normalized = _normalize(key);
    if (RegExp(
      r'password|passwd|passphrase|clientsecret|apisecret|apikey|privatekey|accesstoken|refreshtoken|tokensecret',
    ).hasMatch(normalized)) {
      return true;
    }
    return const {
      'authorization',
      'proxyauthorization',
      'cookie',
      'cookies',
      'setcookie',
      'password',
      'passwd',
      'pwd',
      'passphrase',
      'secret',
      'secrets',
      'clientsecret',
      'token',
      'accesstoken',
      'refreshtoken',
      'idtoken',
      'auth',
      'authentication',
      'authtoken',
      'securitytoken',
      'authorizationcode',
      'oauthcode',
      'authorizationtoken',
      'bearertoken',
      'sessiontoken',
      'apikey',
      'accesskey',
      'accesskeyid',
      'secretaccesskey',
      'privatekey',
      'credential',
      'credentials',
      'signature',
      'sig',
      'session',
      'sessionid',
      'jwt',
      'xapikey',
      'xauthtoken',
      'csrftoken',
      'xcsrftoken',
      'xsrftoken',
      'xxsrftoken',
      'xamzcredential',
      'xamzsignature',
      'xamzsecuritytoken',
      'xgoogcredential',
      'xgoogsignature',
    }.contains(normalized);
  }

  /// Also remember declared secrets with arbitrary names for subsequent text logs.
  String secret(Object? value) {
    _secretNodes = 0;
    _remember(value);
    return marker;
  }

  void _remember(Object? value, [int depth = 0]) {
    if (exhausted) return;
    if (depth > 32 || ++_secretNodes > 16384) {
      exhausted = true;
      return;
    }
    if (value is String && value.isNotEmpty && value != marker) {
      if (value.length > 16384) {
        exhausted = true;
        return;
      }
      final encoded = jsonEncode(value);
      for (final variant in {
        value,
        Uri.encodeComponent(value),
        Uri.encodeQueryComponent(value),
        encoded.substring(1, encoded.length - 1),
      }) {
        if (_secrets.contains(variant)) continue;
        if (_secrets.length >= 2048 ||
            _secretUnits + variant.length > 256 * 1024) {
          exhausted = true;
          return;
        }
        _secrets.add(variant);
        _secretUnits += variant.length;
      }
    } else if (value is Map || value is Iterable) {
      final items = value is Map ? value.values : value as Iterable;
      for (final item in items) {
        _remember(item, depth + 1);
        if (exhausted) break;
      }
    }
  }

  Object? capture(Object? value) {
    // Discover structured credentials before processing sibling text fields.
    _scanNodes = 0;
    _learn(value);
    return exhausted ? marker : _capture(value);
  }

  void _learn(Object? value, [int depth = 0]) {
    if (exhausted || depth > 32 || value is List<int>) return;
    if (++_scanNodes > 100000) {
      exhausted = true;
      return;
    }
    if (value is Map) {
      for (final entry in value.entries) {
        if (exhausted) break;
        if (sensitive('${entry.key}')) {
          secret(entry.value);
        } else {
          _learn(entry.value, depth + 1);
        }
      }
    } else if (value is Iterable) {
      for (final item in value) {
        if (exhausted) break;
        _learn(item, depth + 1);
      }
    } else if (value is String) {
      final trimmed = value.trimLeft();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        try {
          _learn(jsonDecode(value), depth + 1);
        } on FormatException {
          // Textual safeguards handle incomplete payloads.
        }
      }
    }
  }

  Object? _capture(Object? value, [int depth = 0]) {
    if (exhausted) return marker;
    if (depth > 32) {
      return {'omitted': 'Maximum diagnostic nesting depth reached'};
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          text('${entry.key}'): sensitive('${entry.key}')
              ? secret(entry.value)
              : _capture(entry.value, depth + 1),
      };
    }
    if (value is Iterable && value is! List<int>) {
      return [for (final item in value) _capture(item, depth + 1)];
    }
    if (value is String) return text(value);
    if (value == null || value is num || value is bool || value is List<int>) {
      return value;
    }
    return text(value.toString());
  }

  String text(String value) {
    if (exhausted) return marker;
    var result = value;
    // JSON bodies need structural handling, including nested credential objects.
    final trimmed = result.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(result);
        if (decoded is Map || decoded is List) {
          _learn(decoded);
          return jsonEncode(_capture(decoded));
        }
      } on FormatException {
        // Do not expose nested secret objects in an incomplete JSON document.
        final keys = RegExp(r'''["']([^"']+)["']\s*:\s*[\[{]''');
        if (keys.allMatches(result).any((m) => sensitive(m[1]!))) {
          return '[Malformed credential payload omitted]';
        }
      }
    }
    final objects = RegExp(
      r'''(["']?)([a-zA-Z_][a-zA-Z0-9_.-]*)\1\s*[:=]\s*[\[{]''',
    );
    if (objects
        .allMatches(result)
        .any(
          (m) =>
              sensitive(m[2]!) &&
              !result.substring(m.end - 1).startsWith(marker),
        )) {
      return '[Credential object omitted]';
    }
    final urls = <String>[];
    result = result.replaceAllMapped(
      RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false),
      (match) {
        urls.add(_url(match[0]!));
        return '\u0001URL${urls.length - 1}\u0002';
      },
    );
    // Form bodies may percent-encode both field names and values.
    result = result.replaceAllMapped(RegExp(r'(^|[&?])([^\s&=?]+)=([^&\s]*)'), (
      match,
    ) {
      try {
        return sensitive(Uri.decodeQueryComponent(match[2]!))
            ? '${match[1]}${match[2]}=$marker'
            : match[0]!;
      } on FormatException {
        return match[0]!;
      }
    });
    result = result.replaceAll(
      RegExp(
        r'-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----[\s\S]*?-----END (?:[A-Z]+ )?PRIVATE KEY-----',
      ),
      marker,
    );
    result = result.replaceAll(
      RegExp(r'\beyJ[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+\.[a-zA-Z0-9_-]+'),
      marker,
    );
    result = result.replaceAllMapped(
      RegExp(r'\b(Bearer|Basic)\s+[a-zA-Z0-9._~+/=-]+', caseSensitive: false),
      (match) => '${match[1]} $marker',
    );
    result = result.replaceAllMapped(
      RegExp(
        r'\b(authorization|proxy-authorization|cookie|set-cookie)\s*[:=][^\r\n]+',
        caseSensitive: false,
      ),
      (match) => '${match[1]}: $marker',
    );
    result = result.replaceAllMapped(
      RegExp(
        r'''(["']?)([a-zA-Z_][a-zA-Z0-9_.-]{0,127})\1\s*[:=]\s*(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s,;&}\]\r\n]+)''',
      ),
      (match) {
        String key;
        try {
          key = Uri.decodeComponent(match[2]!);
        } on FormatException {
          key = match[2]!;
        }
        if (match[0]!.contains('[REDACTED')) return match[0]!;
        return sensitive(key)
            ? '${match[1]}${match[2]}${match[1]}: "$marker"'
            : match[0]!;
      },
    );
    // HTML input values can have arbitrary field names or attribute ordering.
    result = result.replaceAllMapped(
      RegExp(r'<input\b[^>]*>', caseSensitive: false),
      (match) {
        final input = match[0]!;
        final name = RegExp(
          r'''\b(?:name|id|type)\s*=\s*["']?([^\s"'>]+)''',
          caseSensitive: false,
        );
        if (!name.allMatches(input).any((m) => sensitive(m[1]!))) return input;
        return input.replaceAll(
          RegExp(
            r'''\bvalue\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)''',
            caseSensitive: false,
          ),
          'value="$marker"',
        );
      },
    );
    for (var index = 0; index < urls.length; index++) {
      result = result.replaceAll('\u0001URL$index\u0002', urls[index]);
    }
    for (final known in _secrets) {
      result = result.replaceAll(
        known.length < 4
            ? RegExp('(?<![a-zA-Z0-9])${RegExp.escape(known)}(?![a-zA-Z0-9])')
            : known,
        marker,
      );
    }
    return result;
  }

  String _url(String value) {
    try {
      final uri = Uri.parse(value);
      final callback = RegExp(
        r'oauth|callback|authorize',
        caseSensitive: false,
      ).hasMatch(uri.path);
      String parameters(String raw) => raw
          .split('&')
          .map((part) {
            final separator = part.indexOf('=');
            if (separator < 0) return part;
            final key = Uri.decodeQueryComponent(part.substring(0, separator));
            return sensitive(key) || callback && key.toLowerCase() == 'code'
                ? '${part.substring(0, separator)}=$marker'
                : part;
          })
          .join('&');
      // Preserve ordinary query encoding and parameter order.
      var result = uri.replace(userInfo: '').toString();
      if (uri.hasQuery) {
        result = result.replaceFirst(
          '?${uri.query}',
          '?${parameters(uri.query)}',
        );
      }
      if (uri.hasFragment) {
        result = result.replaceFirst(
          '#${uri.fragment}',
          '#${parameters(uri.fragment)}',
        );
      }
      result = result.replaceAllMapped(
        RegExp(
          r'(/(?:token|secret|password|apikey)/)[^/?#]+',
          caseSensitive: false,
        ),
        (match) => '${match[1]}$marker',
      );
      return result;
    } on FormatException {
      return '[Invalid URL omitted]';
    }
  }
}
