import 'dart:convert';

import 'package:oho/domain/comic_metadata.dart';
import 'package:xml/xml.dart';

/// XML is bounded before parsing; DTDs/entities are rejected, never resolved.
class ComicInfo {
  static const maxBytes = 1024 * 1024;

  static ComicMetadata read(List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException('ComicInfo 超过 1 MB');
    }
    final text = _decodeText(bytes);
    if (RegExp(r'<!\s*(DOCTYPE|ENTITY)', caseSensitive: false).hasMatch(text)) {
      throw const FormatException('ComicInfo 不允许 DTD 或外部实体');
    }
    final root = XmlDocument.parse(text).rootElement;
    if (root.name.local.toLowerCase() != 'comicinfo') {
      throw const FormatException('无效的 ComicInfo');
    }
    String? value(String name) {
      final text = root.childElements
          .where((e) => e.name.local.toLowerCase() == name.toLowerCase())
          .map((e) => e.innerText.trim())
          .firstOrNull;
      return text == null || text.isEmpty ? null : text;
    }

    List<String> values(List<String> fields) => {
      for (final field in fields)
        for (final item in (value(field) ?? '').split(RegExp(r'[,;，；]')))
          if (item.trim().isNotEmpty) item.trim(),
    }.toList();
    return ComicMetadata(
      title: value('Title') ?? value('Series'),
      description: value('Summary'),
      authors: values(['Writer', 'Penciller']),
      tags: values(['Genre', 'Tags']),
      series: value('Series'),
      number: value('Number'),
      volume: value('Volume'),
    );
  }

  static String _decodeText(List<int> bytes) {
    if (bytes.length >= 2) {
      final little =
          (bytes[0] == 0xff && bytes[1] == 0xfe) ||
          (bytes[0] == 0x3c && bytes[1] == 0);
      final big =
          (bytes[0] == 0xfe && bytes[1] == 0xff) ||
          (bytes[0] == 0 && bytes[1] == 0x3c);
      if (little || big) {
        if (bytes.length.isOdd) {
          throw const FormatException('无效的 UTF-16 ComicInfo');
        }
        final start = bytes[0] == 0xff || bytes[0] == 0xfe ? 2 : 0;
        return String.fromCharCodes([
          for (var i = start; i < bytes.length; i += 2)
            little
                ? bytes[i] | (bytes[i + 1] << 8)
                : (bytes[i] << 8) | bytes[i + 1],
        ]);
      }
    }
    return utf8.decode(bytes);
  }

  static String encode(ComicMetadata metadata, String title) {
    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="utf-8"');
    builder.element(
      'ComicInfo',
      nest: () {
        void field(String name, String? value) {
          if (value != null && value.isNotEmpty) {
            builder.element(name, nest: value);
          }
        }

        field('Title', title);
        field('Series', metadata.series);
        field('Number', metadata.number);
        field('Volume', metadata.volume);
        field('Summary', metadata.description);
        field('Writer', metadata.authors.join(', '));
        field('Tags', metadata.tags.join(', '));
      },
    );
    return builder.buildDocument().toXmlString(pretty: true);
  }
}
