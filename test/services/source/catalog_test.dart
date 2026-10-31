import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/services/source/host.dart';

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

  SourceService createCatalog({
    Future<void> Function(Directory)? removeDirectory,
    SourceInteraction? interact,
  }) => SourceService(
    SourcesModel(SourcesRepository(database), secrets: secrets),
    directory,
    runtimeFactory: fixture.start,
    removeDirectory: removeDirectory,
    interact: interact,
  );

  Future<SourceImport> candidate() =>
      SourceImport.read('source.js', Stream.value(utf8.encode(sourceFixture)));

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

  // 保留理由：账号 token 不能落入普通 SQLite；服务重建不能丢失凭据引用。
  // 成本：内存数据库与 fake runtime/secret store，不启动 JS 引擎或系统密钥服务。
  // 范围：验证存储路由，不证明操作系统密钥库本身的安全性。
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

  // Authentication writes must use the real source session, never a preview.
  test(
    'Actions read saved settings and persist selected WebView credentials',
    () async {
      await catalog.close();
      catalog = createCatalog(
        interact: (id, args, cancelled) async {
          expect(id, 'example.demo');
          expect(args['url'], 'https://example.org/login');
          return {
            'result': {'token': 'web-token'},
            'cookies': [
              {
                'name': 'session',
                'value': 'cookie-secret',
                'httpOnly': true,
                'secure': true,
              },
            ],
          };
        },
      );
      await catalog.initialize();
      await catalog.install(await candidate());
      await catalog.setSetting('example.demo', 'token', 'saved-value');
      final revision = catalog.categorySources.single.revision;
      fixture.action = (host, key) async {
        expect(await host('settings.get', {'key': 'token'}), 'saved-value');
        final auth = await host('webview.open', {
          'url': 'https://example.org/login',
        }) as Map;
        // Opening the browser does not automatically import its cookies.
        expect(
          await host('cookies.get', {'url': 'https://example.org/'}),
          isEmpty,
        );
        await host('store.set', {
          'namespace': 'secret',
          'key': 'accessToken',
          'value': (auth['result'] as Map)['token'],
        });
        await host('cookies.set', {
          'url': 'https://example.org/',
          'cookies': auth['cookies'],
        });
        return {'message': 'Logged in'};
      };
      expect(await catalog.runAction('example.demo', 'test'), {
        'message': 'Logged in',
      });
      expect(catalog.categorySources.single.revision, isNot(revision));
      expect(
        await secrets.read('example.demo', 'state/accessToken'),
        jsonEncode('web-token'),
      );
      expect(
        (await database.select(database.sourceState).get()).where(
          (row) => row.key == 'accessToken',
        ),
        isEmpty,
      );
      await catalog.close();
      catalog = createCatalog();
      await catalog.initialize();
      fixture.action = (host, key) async {
        final cookies =
            await host('cookies.get', {'url': 'https://example.org/'}) as List;
        expect((cookies.single as Map)['value'], 'cookie-secret');
        expect((cookies.single as Map)['httpOnly'], true);
        return null;
      };
      await catalog.runAction('example.demo', 'test');
    },
  );

  for (final shuttingDown in [false, true]) {
    test(
      '${shuttingDown ? 'Closing catalog' : 'Disabling source'} cancels an interactive action',
      () async {
        await catalog.close();
        final opened = Completer<void>();
        catalog = createCatalog(
          interact: (id, args, cancelled) async {
            opened.complete();
            await cancelled;
            throw const SourceException('cancelled', 'Browser cancelled');
          },
        );
        await catalog.initialize();
        await catalog.install(await candidate());
        fixture.action = (host, key) =>
            host('webview.open', {'url': 'https://example.org/login'});
        final action = expectLater(
          catalog.runAction('example.demo', 'test'),
          throwsA(
            isA<SourceException>().having(
              (error) => error.code,
              'code',
              'cancelled',
            ),
          ),
        );
        await opened.future;
        if (shuttingDown) {
          await catalog.close().timeout(const Duration(seconds: 2));
        } else {
          await catalog
              .setEnabled('example.demo', false)
              .timeout(const Duration(seconds: 2));
        }
        await action;
        expect(secrets.values, isEmpty);
      },
    );
  }

  // 保留理由：卸载漫画源不能连带删除用户收藏，禁用不能清空源状态。
  // 成本：内存 SQLite、一个 fake source 和一条收藏记录。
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

  // 保留理由：清理失败不能先销毁注册信息和凭据，导致半卸载后无法恢复或重试。
  // 成本：fake 文件删除故障、内存 SQLite，不访问真实账号。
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
}
