import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

/// Bounded LRU parsed-DOM cache used inside source worker isolates and host fallback.
class SourceHtmlCache {
  static const maxBodyBytes = 8 * 1024 * 1024;
  static const _maxEntries = 4;
  final _entries = <({String html, dom.Document document})>[];

  dom.Document _parse(String text) {
    if (text.length > maxBodyBytes ||
        (text.length > maxBodyBytes ~/ 3 &&
            utf8.encode(text).length > maxBodyBytes)) {
      throw const SourceException('limitExceeded', 'HTML too large');
    }
    for (var i = 0; i < _entries.length; i++) {
      if (_entries[i].html == text) {
        final hit = _entries.removeAt(i);
        _entries.add(hit);
        return hit.document;
      }
    }
    final document = html.parse(text);
    _entries.add((html: text, document: document));
    if (_entries.length > _maxEntries) {
      _entries.removeAt(0);
    }
    return document;
  }

  List<Map<String, Object?>> _selectFrom(
    dom.Document document,
    String selector, {
    bool includeHtml = true,
    int limit = 10000,
  }) {
    final bounded = limit.clamp(0, 10000);
    if (bounded == 0) return const [];
    final elements = bounded == 1
        ? [?document.querySelector(selector)]
        : document.querySelectorAll(selector).take(bounded);
    return [
      for (final element in elements)
        {
          'text': element.text,
          if (includeHtml) 'html': element.innerHtml,
          'attributes': {
            for (final entry in element.attributes.entries)
              '${entry.key}': entry.value,
          },
        },
    ];
  }

  static String _htmlText(Object? value) {
    if (value is! String) {
      throw const SourceException('invalidData', 'html must be a string');
    }
    return value;
  }

  List<Map<String, Object?>> select(Map<String, Object?> args) {
    final text = _htmlText(args['html']);
    final selector = sourceString(args['selector'], 'selector');
    final includeHtml = args['includeHtml'] is bool
        ? args['includeHtml'] as bool
        : true;
    final limit = args['limit'] is int ? args['limit'] as int : 10000;
    return _selectFrom(
      _parse(text),
      selector,
      includeHtml: includeHtml,
      limit: limit,
    );
  }

  List<List<Map<String, Object?>>> query(Map<String, Object?> args) {
    final text = _htmlText(args['html']);
    final rawQueries = args['queries'];
    if (rawQueries is! List) {
      throw const SourceException('invalidData', 'queries must be an array');
    }
    final defaultIncludeHtml = args['includeHtml'] is bool
        ? args['includeHtml'] as bool
        : true;
    final defaultLimit = args['limit'] is int ? args['limit'] as int : 10000;
    final document = _parse(text);
    final results = <List<Map<String, Object?>>>[];
    for (final item in rawQueries) {
      if (item is String) {
        results.add(
          _selectFrom(
            document,
            item,
            includeHtml: defaultIncludeHtml,
            limit: defaultLimit,
          ),
        );
      } else if (item is Map) {
        final selector = sourceString(item['selector'], 'selector');
        final includeHtml = item['includeHtml'] is bool
            ? item['includeHtml'] as bool
            : defaultIncludeHtml;
        final limit = item['limit'] is int
            ? item['limit'] as int
            : defaultLimit;
        results.add(
          _selectFrom(
            document,
            selector,
            includeHtml: includeHtml,
            limit: limit,
          ),
        );
      } else {
        throw const SourceException(
          'invalidData',
          'Each query must be a selector string or object',
        );
      }
    }
    return results;
  }
}
