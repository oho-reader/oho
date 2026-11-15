import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/models/source_backup.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/services/backup_archive.dart';
import 'package:oho/data/services/backup_encryption.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/stores/backup_store.dart';
import 'package:oho/data/stores/sources_store.dart';

import '../../helpers/memory_preferences.dart';

const _script = '''/* @oho-source
{"id":"fixture","name":"Fixture","version":"1","apiVersion":1}
*/
fixture script
''';

class _Secrets implements SourceSecrets, PortableSourceSecrets {
  final values = <String, Map<String, String>>{};
  @override
  Future<String?> read(String sourceId, String key) async =>
      values[sourceId]?[key];
  @override
  Future<void> write(String sourceId, String key, String? value) async {
    if (value == null) {
      values[sourceId]?.remove(key);
    } else {
      (values[sourceId] ??= {})[key] = value;
    }
  }

  @override
  Future<void> removeSource(String sourceId) async => values.remove(sourceId);
  @override
  Future<Map<String, String>> exportSource(String sourceId) async => {
    ...?values[sourceId],
  };
}

class _Runtime implements SourceRuntime {
  @override
  Map<String, Object?> get description => {
    'methods': ['getComic', 'getGallery', 'resolveImage'],
    'readingMode': 'gallery',
    'settings': [],
    'explore': [],
    'display': {
      'fields': {},
      'list': {},
      'detail': [],
      'capabilities': {'getComic': []},
    },
  };
  @override
  Future<void> close() async {}
  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async =>
      null;
}

void main() {
  late AppDatabase database;
  late Directory directory;
  late SourceRepository sources;
  late SourcesStore store;
  late _Secrets secrets;
  late BackupRepository backup;
  setUp(() async {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    directory = await Directory.systemTemp.createTemp('oho-source-backup');
    addTearDown(() => directory.delete(recursive: true));
    store = SourcesStore(database);
    secrets = _Secrets();
    sources = SourceRepository(
      SourceRegistry(store, secrets: secrets),
      directory,
      runtimeFactory: (_, _) async => _Runtime(),
    );
    addTearDown(sources.close);
    await sources.initialize();
    backup = BackupRepository(
      BackupStore(database),
      MemoryPreferences(),
      sources: sources,
    );
  });

  test(
    'app export requires password; favorites remains a plain portable archive',
    () async {
      await expectLater(backup.export(BackupKind.app), throwsFormatException);
      final plain = await backup.export(BackupKind.favorites);
      expect(BackupEncryption.isEncrypted(plain), isFalse);
      expect(BackupArchive.decode(plain).containsKey('sources'), isFalse);
    },
  );

  test('encrypted source/auth backup restores scripts, secrets, settings and cookies', () async {
    await sources.install(
      await SourceImport.read('fixture.js', Stream.value(utf8.encode(_script))),
    );
    await store.saveSetting('fixture', 'user', 'account', secret: false);
    await store.saveSetting(
      'fixture',
      'password',
      'never-plaintext',
      secret: true,
    );
    await store.saveState('fixture', 'session', {'active': true});
    await secrets.write('fixture', 'setting/password', 'never-plaintext');
    await secrets.write('fixture', 'state/token', 'session-token');
    final jar = PersistCookieJar(
      storage: FileStorage('${directory.path}/cookies/fixture'),
    );
    await jar.saveFromResponse(Uri.parse('https://example.org/'), [
      Cookie('auth', 'cookie-value'),
    ]);
    final bytes = await backup.export(
      BackupKind.app,
      password: 'backup-password',
    );
    expect(BackupEncryption.isEncrypted(bytes), isTrue);
    expect(
      utf8.decode(bytes, allowMalformed: true),
      isNot(contains('never-plaintext')),
    );
    final inspection = await backup.inspect(
      Stream.value(bytes),
      password: 'backup-password',
    );
    expect(inspection.sources, 1);
    await sources.remove('fixture');
    expect(await secrets.read('fixture', 'state/token'), isNull);
    await backup.restore(inspection, replace: true);
    expect(sources.installed.single.manifest.id, 'fixture');
    expect(sources.installed.single.enabled, isTrue);
    expect(
      await secrets.read('fixture', 'setting/password'),
      'never-plaintext',
    );
    expect(await secrets.read('fixture', 'state/token'), 'session-token');
    expect((await store.setting('fixture', 'user'))!.valueJson, '"account"');
    expect((await store.setting('fixture', 'password'))!.valueJson, isNull);
    expect(await store.state('fixture', 'session'), {'active': true});
    final restoredJar = PersistCookieJar(
      storage: FileStorage('${directory.path}/cookies/fixture'),
    );
    expect(
      (await restoredJar.loadForRequest(Uri.parse('https://example.org/')))
          .single
          .value,
      'cookie-value',
    );
    await secrets.write('fixture', 'state/token', 'new-token');
    await backup.restore(inspection, replace: false);
    expect(await secrets.read('fixture', 'state/token'), 'new-token');
  });

  test('failed data restore rolls source credentials back too', () async {
    await sources.install(
      await SourceImport.read('fixture.js', Stream.value(utf8.encode(_script))),
    );
    await secrets.write('fixture', 'token', 'backup-token');
    final bytes = await backup.export(
      BackupKind.app,
      password: 'backup-password',
    );
    final inspection = await backup.inspect(
      Stream.value(bytes),
      password: 'backup-password',
    );
    await secrets.write('fixture', 'token', 'current-token');
    // Even an empty snapshot must fail the database replacement transaction.
    await database.customStatement(
      "CREATE TRIGGER reject_clear BEFORE DELETE ON favorite_comics BEGIN SELECT RAISE(ABORT, 'Storage unavailable'); END",
    );
    await database.customStatement(
      "INSERT INTO favorite_comics (source, comic_id, title, added_at) VALUES ('fixture', 'x', 'X', 0)",
    );
    await expectLater(
      backup.restore(inspection, replace: true),
      throwsA(isA<Exception>()),
    );
    expect(await secrets.read('fixture', 'token'), 'current-token');
    expect(sources.installed.single.enabled, isTrue);
  });

  test('cookie traversal is rejected before source installation', () async {
    final invalid = SourceBackup(
      script: _script,
      enabled: true,
      order: 0,
      state: {'settings': [], 'state': {}},
      secrets: {},
      cookies: {
        '../outside': base64Encode([1]),
      },
    );
    await expectLater(
      sources.restoreBackups([invalid], replace: true),
      throwsFormatException,
    );
    expect(sources.installed, isEmpty);
  });

  test('wrong password and modified ciphertext fail authentication', () async {
    final bytes = await backup.export(
      BackupKind.app,
      password: 'backup-password',
    );
    await expectLater(
      backup.inspect(Stream.value(bytes), password: 'wrong-password'),
      throwsFormatException,
    );
    final modified = Uint8List.fromList(bytes)..last ^= 1;
    await expectLater(
      backup.inspect(Stream.value(modified), password: 'backup-password'),
      throwsFormatException,
    );
    final missing = await BackupEncryption.encrypt(
      Uint8List.fromList([1, 2, 3]),
      'backup-password',
    );
    final again = await BackupEncryption.encrypt(
      Uint8List.fromList([1, 2, 3]),
      'backup-password',
    );
    expect(missing, isNot(again));
  });

  test(
    'old unencrypted app archives still import without asking for password',
    () async {
      final data = BackupArchive.decode(
        await backup.export(BackupKind.favorites),
      );
      data['type'] = 'oho-app-backup';
      final records = data['data'] as Map;
      records.remove('images');
      final inspection = await backup.inspect(
        Stream.value(BackupArchive.encode(data)),
        requestPassword: () async => fail('Legacy backups have no password'),
      );
      expect(inspection.kind, BackupKind.app);
      expect(inspection.images, 0);
    },
  );
}
