import 'dart:typed_data';

/// Bounds diagnostic values for compact, readable logs.
abstract final class LogValue {
  static const maxTextChars = 4096;
  static const maxStackChars = 16 * 1024;
  static const maxCollectionItems = 32;

  static Object? sanitize(
    Object? value, {
    int depth = 0,
    int maxText = maxTextChars,
  }) {
    if (value == null || value is bool) return value;
    if (value is num) return value.isFinite ? value : value.toString();
    if (value is Uint8List) return '<binary ${value.length} bytes>';
    if (value is String) return truncate(value, maxText);
    if (depth >= 8) return '<max depth>';
    if (value is Map) {
      final result = <String, Object?>{};
      var count = 0;
      for (final entry in value.entries) {
        if (entry.value == null) continue;
        if (count >= maxCollectionItems) break;
        final sanitized = sanitize(
          entry.value,
          depth: depth + 1,
          maxText: maxText,
        );
        if (sanitized != null) {
          result['${entry.key}'] = sanitized;
          count++;
        }
      }
      if (value.length > maxCollectionItems) {
        result['_omitted'] = value.length - maxCollectionItems;
      }
      return result;
    }
    if (value is Iterable) {
      final list = value
          .take(maxCollectionItems)
          .map((item) => sanitize(item, depth: depth + 1, maxText: maxText))
          .toList();
      if (value.length > maxCollectionItems) {
        list.add('... (+${value.length - maxCollectionItems} more)');
      }
      return list;
    }
    return truncate(value.toString(), maxText);
  }

  static String truncate(String value, int maxChars) {
    if (value.length <= maxChars) return value;
    return '${value.substring(0, maxChars)}… [truncated, ${value.length} chars total]';
  }
}
