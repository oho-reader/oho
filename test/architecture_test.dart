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
    for (final directory in ['lib/models', 'lib/services']) {
      for (final file in dartFiles(directory)) {
        expect(
          p.split(p.relative(file.path, from: directory)).length,
          greaterThanOrEqualTo(2),
          reason: file.path,
        );
      }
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
            final businessInterfaces = {
              'lib/services/categories/categories.dart',
              'lib/services/explore/explore.dart',
              'lib/services/favorites/network_favorites.dart',
              'lib/services/search/search.dart',
              'lib/services/comics/comics.dart',
              'lib/services/comics/local.dart',
              'lib/services/comics/directory.dart',
              'lib/services/comics/pagination.dart',
              'lib/services/downloads/downloads.dart',
              'lib/services/source/catalog.dart',
            }.map(p.normalize);
            expect(
              p.isWithin('lib/services/reader', target) ||
                  businessInterfaces.contains(target),
              isTrue,
              reason: '${file.path}: $uri',
            );
          }
          expect(uri, isNot('dart:io'), reason: file.path);
          for (final package in [
            'drift',
            'shared_preferences',
            'flutter_secure_storage',
            'dio',
            'http',
          ]) {
            expect(
              uri.startsWith('package:$package/'),
              isFalse,
              reason: file.path,
            );
          }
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
          if (directory == 'lib/models') {
            forbidDirectories(file, uri, ['lib/services']);
            expect(uri, isNot('dart:io'), reason: file.path);
            for (final package in [
              'dio',
              'http',
              'cookie_jar',
              'connectivity_plus',
              'path_provider',
              'jsf',
            ]) {
              expect(
                uri.startsWith('package:$package/'),
                isFalse,
                reason: file.path,
              );
            }
          } else {
            forbidDirectories(file, uri, ['lib/database']);
            expect(
              uri.startsWith('package:drift/'),
              isFalse,
              reason: file.path,
            );
          }
          for (final package in [
            'shared_preferences',
            'flutter_secure_storage',
          ]) {
            expect(
              uri.startsWith('package:$package/'),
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

  test('Storage plugins are confined to repositories and source tests use fake runtimes', () {
    for (final file in dartFiles('lib')) {
      for (final uri in imports(file)) {
        if (uri.startsWith('package:shared_preferences/') ||
            uri.startsWith('package:flutter_secure_storage/')) {
          expect(
            p.isWithin('lib/database/repositories', p.normalize(file.path)),
            isTrue,
            reason: '${file.path}: $uri',
          );
        }
      }
    }
    for (final file in dartFiles('test')) {
      for (final uri in imports(file)) {
        expect(uri.startsWith('package:jsf/'), isFalse, reason: file.path);
        expect(
          targetPath(file, uri),
          isNot(p.normalize('lib/services/source/jsf_runtime.dart')),
          reason: file.path,
        );
      }
    }
  });

  test('Business and execution libraries have no circular dependencies', () {
    final files = {
      for (final directory in ['lib/models', 'lib/services'])
        for (final file in dartFiles(directory)) p.normalize(file.path): file,
    };
    final visited = <String>{};
    final active = <String>{};
    void visit(String path) {
      expect(
        active,
        isNot(contains(path)),
        reason: 'Import cycle: ${[...active, path].join(' -> ')}',
      );
      if (!visited.add(path)) return;
      active.add(path);
      for (final uri in imports(files[path]!)) {
        final target = targetPath(files[path]!, uri);
        if (files.containsKey(target)) visit(target);
      }
      active.remove(path);
    }

    for (final path in files.keys) {
      visit(path);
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
