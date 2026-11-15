/// Keeps request hosts and paths, but never query values or credentials.
/// Headers and bodies must not be supplied to the logger.
class LogRedaction {
  static final _secretKey = RegExp(
    r'token|secret|password|passwd|authorization|cookie|apikey|accesskey|privatekey|credential|signature|^(?:pwd|sig|auth|code|session|sessionid|jwt)$',
    caseSensitive: false,
  );
  static bool _sensitive(String key) =>
      _secretKey.hasMatch(key.replaceAll(RegExp(r'[^a-zA-Z0-9]'), ''));

  static String url(String value) {
    try {
      final uri = Uri.parse(value);
      if (!uri.hasAuthority) return '[invalid URL]';
      return uri
          .replace(
            userInfo: '',
            fragment: '',
            path: uri.path.replaceAllMapped(
              RegExp(
                r'((?:token|secret|password|apikey)/)[^/]+',
                caseSensitive: false,
              ),
              (match) => '${match[1]}[REDACTED]',
            ),
            queryParameters: uri.hasQuery
                ? {
                    for (final entry in uri.queryParametersAll.entries)
                      entry.key: ['[REDACTED]'],
                  }
                : null,
          )
          .toString();
    } catch (_) {
      return '[invalid URL]';
    }
  }

  static String text(String value, {int limit = 6000}) {
    // Bound processing before applying patterns to untrusted script messages.
    var result = value.length > 32768 ? value.substring(0, 32768) : value;
    result = result.replaceAllMapped(
      RegExp(r'https?://[^\s<>"\x27]+', caseSensitive: false),
      (match) => url(match[0]!),
    );
    result = result.replaceAll(
      RegExp(r'\b(?:Bearer|Basic)\s+[a-zA-Z0-9._~+/=-]+', caseSensitive: false),
      '[REDACTED]',
    );
    // Whole header values, including multi-cookie values and auth schemes.
    result = result.replaceAll(
      RegExp(
        r'\b(?:authorization|proxy-authorization|cookie|set-cookie)\s*[:=][^\r\n]+',
        caseSensitive: false,
      ),
      '[REDACTED HEADER]',
    );
    result = result.replaceAllMapped(
      RegExp(
        r'''(?<![a-zA-Z0-9_.-])(["']?)([a-zA-Z_][a-zA-Z0-9_.-]{0,127})\1\s*[:=]\s*(?:"[^"\r\n]*"|'[^'\r\n]*'|[^\s,;&}\]\r\n]+)''',
      ),
      (match) => _sensitive(match[2]!) ? '${match[2]}=[REDACTED]' : match[0]!,
    );
    if (result.length > limit) {
      result = '${result.substring(0, limit)}\n[truncated]';
    }
    return result;
  }
}
