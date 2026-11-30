import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/source_telemetry.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/source.dart';

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('structured, textual and encoded credentials are removed without hiding browsing details', () {
    final filter = LogRedaction();
    final result = jsonEncode(
      filter.capture({
        'url': 'https://user:pass@example.org/comics/42?q=hello%20world&api_key=url-secret#access_token=fragment-secret',
        'callback': 'https://example.org/oauth/callback?code=oauth-secret&state=original-state',
        'headers': {
          'AUTHORIZATION': 'Bearer header-secret',
          'Set-Cookie': ['session=cookie-secret; HttpOnly'],
          'Accept': 'application/json',
        },
        'json': '{"data":{"refresh_token":"refresh-secret","title":"Original title"}}',
        'form': 'user=alice&pass%77ord=form-secret&query=original-query',
        'html':
            '<input value="html-secret" type="password"><h1>Comic title</h1>',
        'message': 'Authorization: Basic basic-secret\npassword="text-secret"',
        'privateKey': 'private-key-secret',
        'page': 3,
        'cursor': 'original-cursor',
        'code': 'comic-code',
      }),
    );
    for (final secret in [
      'user:pass',
      'url-secret',
      'fragment-secret',
      'oauth-secret',
      'header-secret',
      'cookie-secret',
      'refresh-secret',
      'form-secret',
      'html-secret',
      'basic-secret',
      'text-secret',
      'private-key-secret',
    ]) {
      expect(result, isNot(contains(secret)), reason: secret);
    }
    for (final detail in [
      'comics/42',
      'hello%20world',
      'original-state',
      'application/json',
      'Original title',
      'original-query',
      'Comic title',
      'original-cursor',
      'comic-code',
    ]) {
      expect(result, contains(detail), reason: detail);
    }
  });

  test('nested, malformed and short credentials do not bypass filtering', () {
    final filter = LogRedaction();
    for (final key in [
      'password_confirmation',
      'oauth_token_secret',
      'client_secret_extra',
    ]) {
      expect(LogRedaction.sensitive(key), isTrue);
    }
    expect(
      filter.text('https://example.org/oauth/callback?CODE=uppercase-secret'),
      isNot(contains('uppercase-secret')),
    );
    filter.secret('xy');
    expect(filter.text('xy'), LogRedaction.marker);
    expect(filter.text('proxy'), 'proxy');
    final valid = filter.text(
      '{"headers":{"Cookie":"nested-cookie-secret"},"title":"Visible title"}',
    );
    expect(jsonDecode(valid), {
      'headers': {'Cookie': LogRedaction.marker},
      'title': 'Visible title',
    });
    expect(
      filter.text('{"credentials":{"arbitrary":"nested-malformed-secret"'),
      isNot(contains('nested-malformed-secret')),
    );
    final record = jsonEncode(
      filter.capture({
        'message': 'same-record-secret',
        'body': '{"user_password":"same-record-secret"}',
      }),
    );
    expect(record, isNot(contains('same-record-secret')));
  });

  test('credential memory is bounded and overflow suppresses payloads without losing events', () async {
    for (final oversized in [true, false]) {
      final log = AppLog(console: false);
      addTearDown(log.close);
      if (oversized) {
        log.secret('x' * 16385);
      } else {
        for (var index = 0; index < 2200; index++) {
          log.secret('credential-$index');
        }
      }
      log.record(
        LogLevel.warning,
        'source',
        'script_message',
        message: 'unrecognized-credential',
        fields: {'custom': 'unrecognized-credential'},
      );
      final snapshot = (await log.snapshot()).lines.join();
      expect(snapshot, isNot(contains('unrecognized-credential')));
      expect(snapshot, contains('capacity exceeded'));
      expect(snapshot, contains('script_message'));
      expect(snapshot, contains(log.sessionId));
    }
  });

  test('all log fields, errors and nested context are sanitized before persistence and export', () async {
    final directory = await Directory.systemTemp.createTemp('oho-credentials-');
    addTearDown(() => directory.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final log = AppLog(console: false);
    addTearDown(log.close);
    await log.start(directory: directory);
    final original = {
      'password': 'structured-secret',
      'title': 'Visible comic',
    };
    log.secret('arbitrary-field-secret');
    log.withContext({'arguments': original}, () {
      log.record(
        LogLevel.error,
        'source',
        'call_failed',
        title: 'Bearer title-secret',
        message: 'arbitrary-field-secret',
        fields: {'input': original},
        error: const FormatException(
          'Invalid JSON',
          '{"secrets":"decrypted-backup-secret"}',
          2,
        ),
        stack: StackTrace.fromString('password=stack-secret\nframe:123'),
      );
    });
    await log.flush();
    final snapshot = (await log.snapshot()).lines.join();
    final files = await directory
        .list()
        .where((entry) => entry.path.endsWith('.jsonl'))
        .cast<File>()
        .toList();
    final disk = (await Future.wait(files.map((file) => file.readAsString())))
        .join();
    final exported = await DiagnosticsRepository(log).export();
    for (final output in [snapshot, disk, await exported.readAsString()]) {
      for (final secret in [
        'structured-secret',
        'arbitrary-field-secret',
        'title-secret',
        'decrypted-backup-secret',
        'stack-secret',
      ]) {
        expect(output, isNot(contains(secret)), reason: secret);
      }
      expect(output, contains('Visible comic'));
      expect(output, contains('Invalid JSON'));
      expect(output, contains('frame:123'));
    }
    expect(original['password'], 'structured-secret');
  });

  test(
    'declared secrets and login forms never enter inherited source logs',
    () async {
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final log = AppLog(console: false);
      addTearDown(log.close);
      final source = await SourceInstance.create(
        const SourceManifest({
          'id': 'fixture',
          'name': 'Fixture',
          'version': '0.1.0',
          'apiVersion': 1,
        }),
        r'''
        defineSource({
          readingMode: 'gallery',
          display: {fields: {}, list: {}, detail: [], capabilities: {getComic: []}},
          settings: [{key: 'custom', label: 'Custom', type: 'textfield', secret: true}],
          async onAction({values}, context) {
            await oho.log(values.unusual, context);
            return values.unusual;
          },
          async onSettingChanged({value}, context) {
            await oho.log(value, context);
          },
          getComic() {return {id: '1', title: 'Comic', fields: {}};},
          getGallery() {return {title: 'Gallery', pages: [{id: '1'}]};},
          resolveImage() {return {url: 'https://example.org/image'};}
        });
      ''',
        store: SourcesStore(database),
        secrets: _Secrets(),
        cookies: CookieJar(),
        runtimeFactory: JsfSourceRuntime.start,
        log: log,
      );
      addTearDown(source.close);
      expect(
        await source.call('onAction', {
          'key': 'login',
          'values': {'unusual': 'login-form-secret'},
        }),
        'login-form-secret',
      );
      await source.call('onSettingChanged', {
        'key': 'custom',
        'value': 'setting-hook-secret',
      });
      final text = (await log.snapshot()).lines.join();
      expect(text, isNot(contains('login-form-secret')));
      expect(text, isNot(contains('setting-hook-secret')));
      expect(text, contains('onAction'));
      expect(text, contains('onSettingChanged'));
    },
  );

  test('secret setting reads and failed secret writes are safe without altering host values', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final host = SourceHost(
      telemetry: SourceTelemetry(
        log,
        isSecretSetting: (key) => key == 'custom',
      ),
      cookies: CookieJar(),
      read: (_, _) async => 'read-setting-secret',
      write: (_, _, _) async => throw StateError('write-setting-secret'),
    );
    addTearDown(host.close);
    expect(
      await host.call('settings.get', {'key': 'custom'}),
      'read-setting-secret',
    );
    await expectLater(
      host.call('store.set', {
        'namespace': 'secret',
        'key': 'custom',
        'value': 'write-setting-secret',
      }),
      throwsA(isA<SourceException>()),
    );
    final text = (await log.snapshot()).lines.join();
    expect(text, isNot(contains('read-setting-secret')));
    expect(text, isNot(contains('write-setting-secret')));
  });

  test('legacy logs and temporary exports are removed once, new logs survive restart', () async {
    final directory = await Directory.systemTemp.createTemp('oho-migrate-');
    addTearDown(() => directory.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final legacy = File(
      '${directory.path}/oho-${DateTime.now().millisecondsSinceEpoch}-abcd-1.jsonl',
    );
    await legacy.writeAsString('Bearer legacy-secret');
    final exports = await Directory('${directory.path}/oho_diagnostics')
        .create();
    final oldExport = File('${exports.path}/oho-logs-123.txt');
    await oldExport.writeAsString('Bearer legacy-secret');
    final first = AppLog(console: false);
    await first.start(directory: directory);
    expect(await legacy.exists(), isFalse);
    expect(await oldExport.exists(), isFalse);
    first.record(
      LogLevel.info,
      'app',
      'initialized',
      message: 'Preserved event',
    );
    await first.close();
    final second = AppLog(console: false);
    addTearDown(second.close);
    await second.start(directory: directory);
    expect((await second.snapshot()).lines.join(), contains('Preserved event'));
  });
}
