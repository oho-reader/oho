import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const businessDirectories = [
  'lib/content',
  'lib/library',
  'lib/local',
  'lib/reader',
  'lib/preferences',
];

Iterable<File> dartFiles(String directory) => Directory(directory)
    .listSync(recursive: true)
    .whereType<File>()
    .where(
      (file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'),
    );

Iterable<String> imports(File file) => RegExp(
  r'''^import\s+['"]([^'"]+)['"]''',
  multiLine: true,
).allMatches(file.readAsStringSync()).map((match) => match[1]!);

String targetPath(File file, String uri) {
  if (uri.startsWith('package:oho/')) {
    return p.normalize(p.join('lib', uri.substring('package:oho/'.length)));
  }
  return p.normalize(p.join(p.dirname(file.path), uri));
}

void main() {
  test(
    'UI uses business models and content contracts, not persistence or files',
    () {
      for (final file in dartFiles('lib/ui')) {
        for (final uri in imports(file)) {
          final target = targetPath(file, uri);
          for (final directory in ['lib/database', 'lib/io']) {
            expect(
              p.isWithin(directory, target),
              isFalse,
              reason: '${file.path}: $uri',
            );
          }
          expect(uri, isNot('dart:io'), reason: file.path);
          expect(uri.startsWith('package:drift/'), isFalse, reason: file.path);
        }
      }
    },
  );

  test('Database never depends on business code or UI', () {
    for (final file in dartFiles('lib/database')) {
      for (final uri in imports(file)) {
        final target = targetPath(file, uri);
        for (final directory in [...businessDirectories, 'lib/ui', 'lib/app']) {
          expect(
            p.isWithin(directory, target),
            isFalse,
            reason: '${file.path}: $uri',
          );
        }
      }
    }
  });

  test(
    'Business code does not depend on Widgets or application navigation',
    () {
      for (final directory in businessDirectories) {
        for (final file in dartFiles(directory)) {
          for (final uri in imports(file)) {
            final target = targetPath(file, uri);
            for (final forbidden in ['lib/ui', 'lib/app']) {
              expect(
                p.isWithin(forbidden, target),
                isFalse,
                reason: '${file.path}: $uri',
              );
            }
            if (uri.startsWith('package:flutter/')) {
              expect(uri, 'package:flutter/foundation.dart', reason: file.path);
            }
            expect(
              uri.startsWith('package:drift/'),
              isFalse,
              reason: file.path,
            );
          }
        }
      }
      for (final file in dartFiles('lib/content')) {
        expect(
          imports(file).every((uri) => uri.startsWith('dart:')),
          isTrue,
          reason: '${file.path} must stay pure Dart',
        );
      }
    },
  );

  test('Directory context replaces redundant filename role suffixes', () {
    for (final file in dartFiles('lib/ui/pages')) {
      expect(
        p.basename(file.path).endsWith('_page.dart'),
        isFalse,
        reason: file.path,
      );
    }
    for (final file in dartFiles('lib/database/repositories')) {
      expect(
        p.basename(file.path).endsWith('_repository.dart'),
        isFalse,
        reason: file.path,
      );
    }
  });
}
