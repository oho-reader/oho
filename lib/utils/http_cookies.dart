/// Parses a Cookie request header without losing '=' padding or duplicate names.
/// Cookie attributes are not present in this header and must not be inferred.
List<({String name, String value})> parseCookieHeader(String? header) {
  if (header == null || header.isEmpty) return const [];
  return [
    for (final part in header.split(';'))
      if (part.trim().isNotEmpty) _parseCookie(part.trim()),
  ];
}

({String name, String value}) _parseCookie(String pair) {
  final separator = pair.indexOf('=');
  if (separator <= 0) {
    // Never include raw cookie data in errors.
    throw const FormatException('Invalid Cookie header');
  }
  return (
    name: pair.substring(0, separator).trim(),
    value: pair.substring(separator + 1),
  );
}
