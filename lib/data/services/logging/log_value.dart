import 'dart:convert';
import 'dart:typed_data';

/// JSON evidence with explicit resource limits, never credential redaction.
abstract final class LogValue {
  static const maxTextBytes = 1024 * 1024;

  static Object? capture(Object? value, [int depth = 0]) {
    if (value == null || value is bool || value is num && value.isFinite) {
      return value;
    }
    if (value is Uint8List) {
      return {'kind': 'binary', 'bytes': value.length};
    }
    if (value is String) return text(value);
    if (depth >= 32) {
      return {'omitted': 'Maximum diagnostic nesting depth reached'};
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          '${entry.key}': capture(entry.value, depth + 1),
      };
    }
    if (value is Iterable) {
      return [for (final item in value) capture(item, depth + 1)];
    }
    return text(value.toString());
  }

  static bool incomplete(Object? value) {
    if (value is Map) {
      return value['truncated'] == true ||
          value['omitted'] != null ||
          value.values.any(incomplete);
    }
    return value is Iterable && value.any(incomplete);
  }

  static Object text(String value, {int maxBytes = maxTextBytes}) {
    final bytes = utf8.encode(value);
    if (bytes.length <= maxBytes) return value;
    final half = maxBytes ~/ 2;
    // Decode only complete UTF-8 sequences, preserving both ends of evidence.
    var headEnd = half;
    while (bytes[headEnd] & 0xc0 == 0x80) {
      headEnd--;
    }
    var tailStart = bytes.length - half;
    while (bytes[tailStart] & 0xc0 == 0x80) {
      tailStart++;
    }
    return {
      'truncated': true,
      'reason': 'Text exceeds the $maxBytes byte diagnostic limit',
      'originalBytes': bytes.length,
      'headRange': [0, headEnd],
      'tailRange': [tailStart, bytes.length],
      'head': utf8.decode(bytes.sublist(0, headEnd)),
      'tail': utf8.decode(bytes.sublist(tailStart)),
    };
  }
}
