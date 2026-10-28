import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Iterable<File> dartFiles(String directory) => Directory(directory)
    .listSync(recursive: true)
    .whereType<File>()
    .where(
      (file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'),
    );

Iterable<String> imports(File file) => RegExp(
  r'''^(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
).allMatches(file.readAsStringSync()).map((match) => match[1]!);

String targetPath(File file, String uri) {
  if (uri.startsWith('package:oho/')) {
    return p.normalize(p.join('lib', uri.substring('package:oho/'.length)));
  }
  return p.normalize(p.join(p.dirname(file.path), uri));
}

void forbidDirectories(File file, String uri, List<String> directories) {
  final target = targetPath(file, uri);
  for (final directory in directories) {
    expect(
      p.isWithin(directory, target),
      isFalse,
      reason: '${file.path}: $uri',
    );
  }
}

void main() {
  test('Source directories follow the agreed architecture', () {
    const directories = {
      'app',
      'ui',
      'models',
      'database',
      'services',
      'utils',
    };
    for (final entry in Directory('lib').listSync().whereType<Directory>()) {
      expect(directories, contains(p.basename(entry.path)), reason: entry.path);
    }
    for (final file in dartFiles('lib/services')) {
      expect(
        p.split(p.relative(file.path, from: 'lib/services')).length,
        greaterThanOrEqualTo(2),
        reason: file.path,
      );
    }
  });

  test(
    'UI accesses models and rendering resources rather than persistence',
    () {
      for (final file in dartFiles('lib/ui')) {
        for (final uri in imports(file)) {
          forbidDirectories(file, uri, ['lib/database']);
          final target = targetPath(file, uri);
          if (p.isWithin('lib/services', target)) {
            expect(
              p.isWithin('lib/services/reader', target),
              isTrue,
              reason: '${file.path}: $uri',
            );
          }
          expect(uri, isNot('dart:io'), reason: file.path);
          expect(uri.startsWith('package:drift/'), isFalse, reason: file.path);
        }
      }
    },
  );

  test('Database is independent of models, services and presentation', () {
    for (final file in dartFiles('lib/database')) {
      for (final uri in imports(file)) {
        forbidDirectories(file, uri, [
          'lib/models',
          'lib/services',
          'lib/ui',
          'lib/app',
        ]);
      }
    }
  });

  test('Models and services are independent of presentation and Riverpod', () {
    for (final directory in ['lib/models', 'lib/services']) {
      for (final file in dartFiles(directory)) {
        for (final uri in imports(file)) {
          forbidDirectories(file, uri, ['lib/ui', 'lib/app']);
          if (uri.startsWith('package:flutter/')) {
            final allowed = {
              'package:flutter/foundation.dart',
              if (p.isWithin('lib/services/reader', file.path))
                'package:flutter/painting.dart',
            };
            expect(allowed, contains(uri), reason: file.path);
          }
          expect(
            uri.startsWith('package:flutter_riverpod/'),
            isFalse,
            reason: file.path,
          );
          expect(
            uri.startsWith('package:riverpod/'),
            isFalse,
            reason: file.path,
          );
          if (directory == 'lib/services') {
            forbidDirectories(file, uri, ['lib/database']);
            expect(
              uri.startsWith('package:drift/'),
              isFalse,
              reason: file.path,
            );
          }
        }
      }
    }
  });

  test('Only the source runtime adapter depends on the JS engine package', () {
    for (final file in dartFiles('lib')) {
      for (final uri in imports(file)) {
        if (uri.startsWith('package:jsf/')) {
          expect(
            p.normalize(file.path),
            p.normalize('lib/services/source/jsf_runtime.dart'),
          );
        }
      }
    }
  });

  test('Controllers do not depend on Widget context or rendering', () {
    for (final file in dartFiles(
      'lib/ui',
    ).where((file) => file.path.endsWith('_controller.dart'))) {
      expect(
        file.readAsStringSync(),
        isNot(contains('BuildContext')),
        reason: file.path,
      );
      for (final uri in imports(file)) {
        expect(uri, isNot('package:flutter/material.dart'), reason: file.path);
      }
    }
  });
}
