import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _directives = RegExp(r'''(?:import|export)\s+['"]([^'"]+)['"]''');

String? _localPath(String file, String uri) {
  if (uri.startsWith('package:oho/')) {
    return 'lib/${uri.substring('package:oho/'.length)}';
  }
  if (Uri.parse(uri).hasScheme) return null;
  final resolved = Uri.file(file).resolve(uri).normalizePath().path;
  return resolved.startsWith('/') ? resolved.substring(1) : resolved;
}

void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'),
      );
  final imports = <String, List<String>>{
    for (final file in files)
      file.path.replaceAll('\\', '/'): [
        for (final match in _directives.allMatches(file.readAsStringSync()))
          match.group(1)!,
      ],
  };

  test('domain depends only on Dart SDK and domain files', () {
    final violations = <String>[];
    for (final file in imports.keys.where(
      (path) => path.startsWith('lib/domain/'),
    )) {
      for (final uri in imports[file]!) {
        if (uri.startsWith('dart:')) continue;
        final target = _localPath(file, uri);
        if (target == null || !target.startsWith('lib/domain/')) {
          violations.add('$file -> $uri');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('data, UI and persistence retain responsibility-based dependencies', () {
    final violations = <String>[];
    for (final entry in imports.entries) {
      final file = entry.key;
      for (final uri in entry.value) {
        final target = _localPath(file, uri);
        bool targets(String prefix) => target?.startsWith(prefix) ?? false;
        final invalid =
            (file.startsWith('lib/data/') &&
                (targets('lib/ui/') || targets('lib/app/'))) ||
            (file.startsWith('lib/ui/') &&
                (targets('lib/app/') ||
                    targets('lib/data/stores/') ||
                    targets('lib/data/services/database/') ||
                    uri.startsWith('package:drift/'))) ||
            (file.startsWith('lib/data/services/') &&
                (targets('lib/data/repositories/') ||
                    target == 'lib/data/providers.dart')) ||
            (file.startsWith('lib/data/repositories/') &&
                (targets('lib/data/services/database/') ||
                    uri.startsWith('package:drift/') ||
                    uri.endsWith('.g.dart'))) ||
            (file.startsWith('lib/ui/core/') &&
                targets('lib/ui/') &&
                !targets('lib/ui/core/') &&
                target != 'lib/ui/app_theme.dart');
        if (invalid) violations.add('$file -> $uri');
      }
    }
    expect(violations, isEmpty);
  });

  test('repository dependency graph is acyclic', () {
    final graph = <String, List<String>>{
      for (final entry in imports.entries.where(
        (entry) => entry.key.startsWith('lib/data/repositories/'),
      ))
        entry.key: [
          for (final uri in entry.value)
            if (_localPath(entry.key, uri) case final String target)
              if (target.startsWith('lib/data/repositories/')) target,
        ],
    };
    final visited = <String>{};
    final active = <String>[];
    void visit(String file) {
      if (active.contains(file)) {
        fail('Repository cycle: ${[...active, file].join(' -> ')}');
      }
      if (!visited.add(file)) return;
      active.add(file);
      for (final dependency in graph[file] ?? <String>[]) {
        visit(dependency);
      }
      active.removeLast();
    }

    for (final file in graph.keys) {
      visit(file);
    }
  });

  test(
    'shared comic rendering does not resolve data or subscribe to providers',
    () {
      for (final name in [
        'comic_list',
        'comic_list_item',
        'comic_tags',
        'source_comic_sliver',
      ]) {
        final file = 'lib/ui/core/comics/$name.dart';
        expect(imports, contains(file));
        for (final uri in imports[file]!) {
          final target = _localPath(file, uri);
          expect(uri, isNot(contains('riverpod')), reason: file);
          expect(target ?? '', isNot(startsWith('lib/data/')), reason: file);
        }
      }
    },
  );
}
