import 'dart:convert';

import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

/// A JSON header is parsed without executing any JavaScript.
SourceManifest parseSourceManifest(String script) {
  if (utf8.encode(script).length > SourceManifest.maxScriptBytes ||
      script.contains('\u0000')) {
    throw const SourceException(
      'invalidManifest',
      'Invalid or oversized script',
    );
  }
  final match = RegExp(r'^\s*/\*\s*@oho-source\s*\n([\s\S]*?)\*/')
      .firstMatch(script);
  if (match == null) {
    throw const SourceException(
      'invalidManifest',
      'Missing @oho-source JSON header',
    );
  }
  try {
    final json = sourceObject(jsonDecode(match[1]!), 'manifest');
    final id = sourceString(json['id'], 'id');
    if (id == 'local' ||
        id.length > 128 ||
        !RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$').hasMatch(id)) {
      throw const SourceException(
        'invalidManifest',
        'Invalid or reserved source id',
      );
    }
    sourceString(json['name'], 'name');
    sourceString(json['version'], 'version');
    if (json['apiVersion'] is! int ||
        json['apiVersion'] != SourceManifest.apiVersion) {
      throw const SourceException(
        'incompatibleApi',
        'Only apiVersion 1 is supported',
      );
    }
    return SourceManifest(Map.unmodifiable(json));
  } on SourceException {
    rethrow;
  } catch (error) {
    throw SourceException('invalidManifest', '$error');
  }
}
