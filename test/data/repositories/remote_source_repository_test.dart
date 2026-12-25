import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/remote_source_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/remote_catalog.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/stores/source_repositories_store.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/remote_source.dart';
import 'package:oho/domain/source.dart';

class _MemoryTransport implements RemoteSourceTransport {
  final Map<String, Uint8List> responses = {};
  bool closed = false;

  void putText(String url, String text) {
    responses[url] = Uint8List.fromList(utf8.encode(text));
  }

  @override
  Future<Uint8List> getBytes(Uri uri, {required int maxBytes}) async {
    final data = responses[uri.toString()];
    if (data == null) {
      throw SourceException('requestFailed', '404 for $uri');
    }
    if (data.length > maxBytes) {
      throw const SourceException('invalidManifest', 'Too large');
    }
    return data;
  }

  @override
  void close() => closed = true;
}

class _FakeRuntime implements SourceRuntime {
  @override
  Map<String, Object?> get description => {
    'readingMode': 'gallery',
    'methods': ['getComic', 'getGallery', 'resolveImage'],
    'settings': const <Object?>[],
    'filters': const <Object?>[],
    'explore': const <Object?>[],
    'display': {
      'fields': const <String, Object?>{},
      'list': const <String, Object?>{},
      'detail': const <String>[],
      'capabilities': {'getComic': const <String>[]},
    },
  };

  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async =>
      null;

  @override
  Future<void> close() async {}
}

class _MemorySecrets implements SourceSecrets, PortableSourceSecrets {
  final Map<String, Map<String, String>> _values = {};

  @override
  Future<String?> read(String sourceId, String key) async =>
      _values[sourceId]?[key];

  @override
  Future<void> write(String sourceId, String key, String? value) async {
    if (value == null) {
      _values[sourceId]?.remove(key);
    } else {
      _values.putIfAbsent(sourceId, () => {})[key] = value;
    }
  }

  @override
  Future<void> removeSource(String sourceId) async {
    _values.remove(sourceId);
  }

  @override
  Future<Map<String, String>> exportSource(String sourceId) async =>
      Map<String, String>.from(_values[sourceId] ?? const {});
}

String _makeScript({
  required String id,
  required String name,
  required String version,
  int apiVersion = 1,
}) =>
    '''/* @oho-source
{
  "id": "$id",
  "name": "$name",
  "version": "$version",
  "apiVersion": $apiVersion
}
*/
defineSource({});
''';

Map<String, Object?> _makeEntry({
  required String id,
  required String name,
  required String version,
  required String path,
  required String script,
  int apiVersion = 1,
  String? sha256Override,
  int? sizeOverride,
}) {
  final bytes = utf8.encode(script);
  return {
    'id': id,
    'name': name,
    'version': version,
    'apiVersion': apiVersion,
    'path': path,
    'size': sizeOverride ?? bytes.length,
    'sha256': sha256Override ?? sha256.convert(bytes).toString(),
  };
}

void main() {
  group('URL, path, and SemVer rules', () {
    test(
      'validateRepositoryIndexUrl accepts HTTPS and localhost HTTP only',
      () {
        expect(
          validateRepositoryIndexUrl(
            'https://raw.githubusercontent.com/oho-reader/oho-sources/main/index.json',
          ).scheme,
          'https',
        );
        expect(
          validateRepositoryIndexUrl('http://localhost:8080/index.json').host,
          'localhost',
        );
        expect(
          validateRepositoryIndexUrl('http://127.0.0.1:8080/index.json').host,
          '127.0.0.1',
        );
        expect(
          () => validateRepositoryIndexUrl('http://example.com/index.json'),
          throwsFormatException,
        );
        expect(
          () => validateRepositoryIndexUrl(
            'https://user:pass@example.com/i.json',
          ),
          throwsFormatException,
        );
        expect(
          () =>
              validateRepositoryIndexUrl('https://example.com/index.json#frag'),
          throwsFormatException,
        );
      },
    );

    test('resolveRemoteScriptUri enforces relative same-origin .js paths', () {
      final base = Uri.parse('https://example.com/repo/index.json');
      expect(
        resolveRemoteScriptUri(base, 'sources/demo.js').toString(),
        'https://example.com/repo/sources/demo.js',
      );
      for (final bad in [
        '/sources/demo.js',
        '../secret.js',
        'sources/../demo.js',
        'https://evil.com/demo.js',
        'sources/demo.txt',
        'sources\\demo.js',
      ]) {
        expect(() => resolveRemoteScriptUri(base, bad), throwsFormatException);
      }
    });

    test('compareSemver and isNewerVersion follow SemVer precedence', () {
      expect(isNewerVersion('0.2.0', '0.1.0'), isTrue);
      expect(isNewerVersion('1.0.0', '1.0.0-beta.1'), isTrue);
      expect(isNewerVersion('1.0.0-beta.2', '1.0.0-beta.1'), isTrue);
      expect(isNewerVersion('0.1.0', '0.1.0'), isFalse);
      expect(isNewerVersion('0.1.0', '0.2.0'), isFalse);
      expect(isNewerVersion('invalid', '0.1.0'), isFalse);
    });
  });

  group('RemoteSourceRepository', () {
    late AppDatabase db;
    late Directory tempDir;
    late SourceRepository sources;
    late _MemoryTransport transport;
    late RemoteSourceRepository remote;

    setUp(() async {
      db = AppDatabase.withExecutor(NativeDatabase.memory());
      await db.open();
      tempDir = await Directory.systemTemp.createTemp('oho_remote_source_test');
      sources = SourceRepository(
        SourceRegistry(SourcesStore(db), secrets: _MemorySecrets()),
        tempDir,
        runtimeFactory: (_, _) async => _FakeRuntime(),
      );
      await sources.initialize();
      transport = _MemoryTransport();
      remote = RemoteSourceRepository(
        SourceRepositoriesStore(db),
        sources,
        client: RemoteSourceCatalogClient(transport: transport),
      );
      await remote.initialize();
    });

    tearDown(() async {
      remote.close();
      await sources.close();
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('previews, adds, installs, detects same-origin updates, and rejects tampered scripts', () async {
      const repoUrl = 'https://example.com/oho/index.json';
      const scriptUrl = 'https://example.com/oho/sources/demo.js';
      final scriptV1 = _makeScript(id: 'demo', name: 'Demo', version: '0.1.0');
      final scriptV2 = _makeScript(id: 'demo', name: 'Demo', version: '0.2.0');

      transport.putText(scriptUrl, scriptV1);
      transport.putText(
        repoUrl,
        jsonEncode({
          'formatVersion': 1,
          'name': 'Official Test Repo',
          'sources': [
            _makeEntry(
              id: 'demo',
              name: 'Demo',
              version: '0.1.0',
              path: 'sources/demo.js',
              script: scriptV1,
            ),
            _makeEntry(
              id: 'future',
              name: 'Future',
              version: '1.0.0',
              apiVersion: 2,
              path: 'sources/future.js',
              script: _makeScript(
                id: 'future',
                name: 'Future',
                version: '1.0.0',
                apiVersion: 2,
              ),
            ),
          ],
        }),
      );

      final preview = await remote.previewRepository(repoUrl);
      expect(preview.name, 'Official Test Repo');
      expect(preview.sources.length, 2);
      expect(remote.repositories, isEmpty);

      await remote.addRepository(preview);
      expect(remote.repositories.length, 1);
      expect(
        remote.statusOf(preview.sources[0]),
        RemoteSourceStatus.notInstalled,
      );
      expect(
        remote.statusOf(preview.sources[1]),
        RemoteSourceStatus.incompatible,
      );

      await remote.installEntry(preview.sources[0], replace: false);
      expect(sources.installed.length, 1);
      expect(sources.installed.first.repositoryUrl, repoUrl);
      expect(remote.statusOf(preview.sources[0]), RemoteSourceStatus.installed);

      // Publish v0.2.0 in the same repo
      transport.putText(scriptUrl, scriptV2);
      transport.putText(
        repoUrl,
        jsonEncode({
          'formatVersion': 1,
          'name': 'Official Test Repo',
          'sources': [
            _makeEntry(
              id: 'demo',
              name: 'Demo',
              version: '0.2.0',
              path: 'sources/demo.js',
              script: scriptV2,
            ),
          ],
        }),
      );

      await remote.refreshAll();
      final updates = remote.availableUpdates();
      expect(updates.keys, contains('demo'));
      expect(remote.isSameOriginUpdate(updates['demo']!), isTrue);

      final updatedCount = await remote.updateAll();
      expect(updatedCount, 1);
      expect(sources.installed.first.manifest.version, '0.2.0');
      expect(remote.availableUpdates(), isEmpty);

      // Tampered script bytes must fail SHA-256 verification
      transport.putText(scriptUrl, '$scriptV2//tampered');
      await expectLater(
        remote.installEntry(updates['demo']!, replace: true),
        throwsA(
          isA<SourceException>().having(
            (e) => e.code,
            'code',
            'integrityFailed',
          ),
        ),
      );
    });

    test('updateAll ignores locally-imported sources with same id', () async {
      const repoUrl = 'https://example.com/oho/index.json';
      const scriptUrl = 'https://example.com/oho/sources/demo.js';
      final localV1 = _makeScript(id: 'demo', name: 'Demo', version: '0.1.0');
      final remoteV2 = _makeScript(id: 'demo', name: 'Demo', version: '0.2.0');

      final candidate = await SourceImport.read(
        'demo.js',
        Stream.value(utf8.encode(localV1)),
      );
      await sources.install(candidate, replace: false);
      expect(sources.installed.first.repositoryUrl, isNull);

      transport.putText(scriptUrl, remoteV2);
      transport.putText(
        repoUrl,
        jsonEncode({
          'formatVersion': 1,
          'name': 'Repo',
          'sources': [
            _makeEntry(
              id: 'demo',
              name: 'Demo',
              version: '0.2.0',
              path: 'sources/demo.js',
              script: remoteV2,
            ),
          ],
        }),
      );

      final preview = await remote.previewRepository(repoUrl);
      await remote.addRepository(preview);
      expect(
        remote.statusOf(preview.sources.first),
        RemoteSourceStatus.updatable,
      );
      expect(remote.isSameOriginUpdate(preview.sources.first), isFalse);
      expect(remote.availableUpdates(), isEmpty);
      expect(await remote.updateAll(), 0);
    });

    test('exports and restores repository configs', () async {
      const repoUrl = 'https://example.com/oho/index.json';
      transport.putText(
        repoUrl,
        jsonEncode({'formatVersion': 1, 'name': 'Repo A', 'sources': const []}),
      );
      await remote.addRepository(await remote.previewRepository(repoUrl));
      final exported = await remote.exportBackups();
      expect(exported.length, 1);

      await remote.removeRepository(repoUrl);
      expect(remote.repositories, isEmpty);

      await remote.restoreBackups(exported, replace: true);
      expect(remote.repositories.map((r) => r.url), [repoUrl]);
    });
  });
}
