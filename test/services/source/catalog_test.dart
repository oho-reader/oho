import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/source/catalog.dart';

import '../../support/source_fixture.dart';
import '../../support/source_secrets.dart';

class RemovalTrackingSecrets extends MemorySourceSecrets {
  int removals = 0;
  @override
  Future<void> removeSource(String sourceId) async {
    removals++;
    await super.removeSource(sourceId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late SourceService catalog;
  late MemorySourceSecrets secrets;
  late SourceFixture fixture;
  const template = sourceFixture;

  SourceService createCatalog({
    Future<void> Function(Directory)? removeDirectory,
  }) => SourceService(
    SourcesModel(SourcesRepository(database), secrets: secrets),
    directory,
    runtimeFactory: fixture.start,
    removeDirectory: removeDirectory,
  );

  Future<SourceImport> candidate([String? script]) => SourceImport.read(
    'source.js',
    Stream.value(utf8.encode(script ?? template)),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_sources_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    secrets = MemorySourceSecrets();
    fixture = SourceFixture();
    catalog = createCatalog();
    await catalog.initialize();
  });
  tearDown(() async {
    await catalog.close();
    await database.close();
    await directory.delete(recursive: true);
  });

  test('Catalog installs runtime declarations, exposes settings and forwards content calls', () async {
    await catalog.install(await candidate());
    expect(catalog.installed.single.manifest.id, 'example.demo');
    expect(catalog.installed.single.error, isNull);
    final plugin = await catalog.load('example.demo');
    expect(await catalog.load('example.demo'), same(plugin));
    expect(
      (await plugin.call('getComic', {'comicId': 'demo'}) as Map)['title'],
      'Demo comic',
    );
    expect(
      (await plugin.call('getChapters', {'comicId': 'demo'}) as Map)['items'],
      hasLength(1),
    );
    final chapter = await plugin.call('getChapter', {
      'comicId': 'demo',
      'chapterId': 'main',
    }) as Map;
    final image = await plugin.call('resolveImage', {
      'page': (chapter['pages'] as List).first,
    }) as Map;
    expect(image['url'], 'https://example.org/demo/1.jpg');
    expect(await plugin.call('search', {'query': 'demo'}), isA<Map>());
    expect(
      await plugin.call('getList', {
        'target': {'kind': 'latest'},
      }),
      isA<Map>(),
    );
    expect(
      await plugin.call('resolveCover', {
        'url': 'https://example.org/cover.jpg',
      }),
      isA<Map>(),
    );
    expect(await plugin.settings(), hasLength(5));
    await plugin.call('onAction', {'key': 'test'});
    expect((await plugin.settings()).last['value'], '1');
  });

  test(
    'Batch settings validate before writes and invalidate content only once',
    () async {
      await catalog.install(await candidate());
      final plugin = await catalog.load('example.demo');
      final before = catalog.explore.single.revision;
      var notifications = 0;
      catalog.addListener(() => notifications++);
      await expectLater(
        catalog.applySettings('example.demo', {
          'token': 'not-committed',
          'cdn': 'invalid',
        }),
        throwsA(isA<SourceException>()),
      );
      expect(await plugin.settingValue('token'), isNull);
      expect(await plugin.settingValue('cdn'), 'https://example.org');
      expect(catalog.explore.single.revision, before);
      expect(notifications, 0);
      await catalog.applySettings('example.demo', {
        'cdn': 'https://cdn.example.org',
        'highQuality': false,
        'token': 'saved-token',
      });
      expect(notifications, 1);
      expect(catalog.explore.single.revision, isNot(before));
      expect(await plugin.settingValue('token'), 'saved-token');
      expect(await plugin.settingValue('cdn'), 'https://cdn.example.org');
    },
  );

  test(
    'Preview uses drafts without changing the loaded plugin, state or revision',
    () async {
      await catalog.install(await candidate());
      final plugin = await catalog.load('example.demo');
      final before = catalog.explore.single.revision;
      final result = await catalog.testAction('example.demo', 'test', {
        'token': 'draft-token',
      });
      expect((result as Map)['message'], 'Plugin is working');
      expect(fixture.actionValues!['token'], 'draft-token');
      expect(await plugin.settingValue('token'), isNull);
      expect((await plugin.settings()).last['value'], '0');
      expect(catalog.explore.single.revision, before);
      expect(plugin.isClosed, isFalse);
    },
  );

  test('Replacement requires confirmation; failed validation leaves old plugin usable', () async {
    await catalog.install(await candidate());
    final old = await catalog.load('example.demo');
    await expectLater(
      catalog.install(await candidate()),
      throwsA(
        isA<SourceException>().having(
          (error) => error.code,
          'code',
          'alreadyInstalled',
        ),
      ),
    );
    fixture.failStart = true;
    try {
      await expectLater(
        catalog.install(await candidate(), replace: true),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'loadFailed',
          ),
        ),
      );
    } finally {
      fixture.failStart = false;
    }
    expect(await catalog.load('example.demo'), same(old));
    await catalog.setSetting('example.demo', 'cdn', 'https://cdn.example.org');
    final changed = template.replaceFirst(
      '"version": "0.1.0"',
      '"version": "0.2.0"',
    );
    await catalog.install(await candidate(changed), replace: true);
    expect(old.isClosed, isTrue);
    expect(catalog.installed.single.manifest.version, '0.2.0');
    expect(
      await (await catalog.load('example.demo')).settingValue('cdn'),
      'https://cdn.example.org',
    );
  });

  test('Settings/state survive close and restart; secrets never enter plain SQLite', () async {
    await catalog.install(await candidate());
    await catalog.setSetting('example.demo', 'cdn', 'https://cdn.example.org');
    await catalog.setSetting('example.demo', 'token', 'sensitive-token');
    await (await catalog.load('example.demo'))
        .call('onAction', {'key': 'test'});
    final stored = await database.select(database.sourceSettings).get();
    expect(stored.singleWhere((row) => row.key == 'token').valueJson, isNull);
    expect(stored.singleWhere((row) => row.key == 'token').secret, isTrue);
    await catalog.close();
    catalog = createCatalog();
    await catalog.initialize();
    final plugin = await catalog.load('example.demo');
    expect(await plugin.settingValue('cdn'), 'https://cdn.example.org');
    expect(await plugin.settingValue('token'), 'sensitive-token');
    expect((await plugin.settings()).last['value'], '1');
  });

  test(
    'Sources cannot read another source settings or private state',
    () async {
      await catalog.install(await candidate());
      await catalog.install(
        await candidate(
          template.replaceFirst('"example.demo"', '"example.other"'),
        ),
      );
      await catalog.setSetting(
        'example.demo',
        'cdn',
        'https://cdn.example.org',
      );
      await (await catalog.load('example.demo'))
          .call('onAction', {'key': 'test'});
      final other = await catalog.load('example.other');
      expect(await other.settingValue('cdn'), 'https://example.org');
      expect((await other.settings()).last['value'], '0');
    },
  );

  test('Disable unloads source and retains state; uninstall removes only source-owned data', () async {
    await catalog.install(await candidate());
    final plugin = await catalog.load('example.demo');
    await catalog.setSetting('example.demo', 'token', 'secret');
    await plugin.call('onAction', {'key': 'test'});
    await database
        .into(database.favoriteComics)
        .insert(
          FavoriteComic(
            source: 'example.demo',
            comicId: 'demo',
            title: 'Saved',
            addedAt: 1,
          ),
        );
    await catalog.setEnabled('example.demo', false);
    expect(plugin.isClosed, isTrue);
    await expectLater(
      catalog.load('example.demo'),
      throwsA(
        isA<SourceException>().having(
          (error) => error.code,
          'code',
          'disabled',
        ),
      ),
    );
    expect(await database.select(database.sourceSettings).get(), isNotEmpty);
    await catalog.setEnabled('example.demo', true);
    expect(
      (await (await catalog.load('example.demo')).settings()).last['value'],
      '1',
    );
    await catalog.remove('example.demo');
    expect(catalog.installed, isEmpty);
    expect(await database.select(database.sourceSettings).get(), isEmpty);
    expect(await database.select(database.sourceState).get(), isEmpty);
    expect(secrets.values, isEmpty);
    expect(await database.select(database.favoriteComics).get(), hasLength(1));
  });

  test('Cookie cleanup failure preserves registry and secrets until removal is retried', () async {
    await catalog.close();
    final trackingSecrets = RemovalTrackingSecrets();
    secrets = trackingSecrets;
    var failCleanup = true;
    var cleanups = 0;
    catalog = createCatalog(
      removeDirectory: (cookies) async {
        cleanups++;
        if (failCleanup) {
          throw const FileSystemException('cookie cleanup failed');
        }
        await cookies.delete(recursive: true);
      },
    );
    await catalog.initialize();
    await catalog.install(await candidate());
    await catalog.setSetting('example.demo', 'token', 'test-token');
    await (await catalog.load('example.demo'))
        .call('onAction', {'key': 'test'});
    final record = (await database.select(database.sources).get()).single;
    final beforeSecrets = Map<String, String>.of(secrets.values);
    final cookies = Directory('${directory.path}/cookies/example.demo');
    await cookies.create(recursive: true);

    await expectLater(
      catalog.remove('example.demo'),
      throwsA(isA<FileSystemException>()),
    );
    expect(cleanups, 1);
    expect(trackingSecrets.removals, 0);
    expect(secrets.values, beforeSecrets);
    expect((await database.select(database.sources).get()).single, record);
    expect(await database.select(database.sourceSettings).get(), isNotEmpty);
    expect(await database.select(database.sourceState).get(), isNotEmpty);
    expect(catalog.installed.single.manifest.id, 'example.demo');
    expect(await cookies.exists(), isTrue);
    expect(
      await (await catalog.load('example.demo')).settingValue('token'),
      'test-token',
    );

    failCleanup = false;
    await catalog.remove('example.demo');
    expect(cleanups, 2);
    expect(trackingSecrets.removals, 1);
    expect(secrets.values, isEmpty);
    expect(catalog.installed, isEmpty);
    expect(await database.select(database.sources).get(), isEmpty);
    expect(await database.select(database.sourceSettings).get(), isEmpty);
    expect(await database.select(database.sourceState).get(), isEmpty);
    expect(await cookies.exists(), isFalse);
    expect(
      await File('${directory.path}/scripts/${record.scriptName}').exists(),
      isFalse,
    );
  });

  test('One broken installed script does not prevent startup; orphan scripts are cleaned', () async {
    await catalog.install(await candidate());
    final record = (await database.select(database.sources).get()).single;
    await catalog.close();
    await File('${directory.path}/scripts/${record.scriptName}')
        .writeAsString('broken');
    final orphan = File('${directory.path}/scripts/orphan.js');
    await orphan.writeAsString('orphan');
    catalog = createCatalog();
    await catalog.initialize();
    expect(catalog.installed.single.error, isNotNull);
    expect(await orphan.exists(), isFalse);
  });

  test('Setting validation rejects unknown keys, invalid types and dropdown values', () async {
    await catalog.install(await candidate());
    for (final (key, value) in [
      ('missing', 'x'),
      ('highQuality', 'yes'),
      ('cdn', 'unknown'),
      ('test', 'x'),
    ]) {
      await expectLater(
        catalog.setSetting('example.demo', key, value),
        throwsA(isA<SourceException>()),
      );
    }
  });

  test('Reserved IDs, incompatible versions, traversal IDs and oversized imports fail before execution', () async {
    for (final id in ['local', '../bad', 'Bad/Id']) {
      await expectLater(
        candidate(template.replaceFirst('"example.demo"', '"$id"')),
        throwsA(isA<SourceException>()),
      );
    }
    await expectLater(
      candidate(template.replaceFirst('"apiVersion": 1', '"apiVersion": 99')),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      SourceImport.read('source.zip', Stream.value([])),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      SourceImport.read(
        'source.js',
        Stream.value(List.filled(SourceManifest.maxScriptBytes + 1, 32)),
      ),
      throwsA(isA<SourceException>()),
    );
  });
}
