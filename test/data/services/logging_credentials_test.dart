import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/services/sources/source_telemetry.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/source.dart';

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sensitive header and field matching is targeted, not over-broad', () {
    for (final header in [
      'Authorization',
      'Proxy-Authorization',
      'Cookie',
      'Set-Cookie',
      'X-Api-Key',
      'X-Auth-Token',
      'X-CSRF-Token',
      'X-XSRF-Token',
    ]) {
      expect(LogRedaction.isSensitiveHeader(header), isTrue, reason: header);
    }
    for (final header in [
      'Accept',
      'Content-Type',
      'Referer',
      'Retry-After',
      'CF-Ray',
    ]) {
      expect(LogRedaction.isSensitiveHeader(header), isFalse, reason: header);
    }

    for (final field in [
      'password',
      'passwd',
      'apiKey',
      'api_key',
      'accessToken',
      'refresh_token',
      'clientSecret',
      'privateKey',
      'secret',
      'cookie',
      'authorization',
      'jwt',
    ]) {
      expect(LogRedaction.isSensitiveField(field), isTrue, reason: field);
    }
    for (final field in [
      'url',
      'finalUrl',
      'session',
      'sessionId',
      'sig',
      'signature',
      'token',
      'comicId',
      'query',
    ]) {
      expect(LogRedaction.isSensitiveField(field), isFalse, reason: field);
    }
  });

  test('redactUrl strips userInfo and explicit credential params while keeping ordinary URLs intact', () {
    expect(
      LogRedaction.redactUrl(
        'https://user:pass@cdn.example.org/img/123.jpg?sig=abc123&token=cdn999&session=s1&api_key=url-secret#access_token=frag-secret',
      ),
      'https://cdn.example.org/img/123.jpg?sig=abc123&token=cdn999&session=s1&api_key=[REDACTED]#access_token=[REDACTED]',
    );
    const normalUrl =
        'https://example.org/comics/42?q=hello%20world&token=t1&sig=s2&session=xyz';
    expect(LogRedaction.redactUrl(normalUrl), normalUrl);
  });

  test('redactText hides explicit secrets without learning substrings or corrupting URLs', () {
    final text = [
      'Authorization: Bearer bearer-secret-123',
      'Cookie: session_cookie=cookie-secret-456',
      '-----BEGIN RSA PRIVATE KEY-----\nMIIEowIBAAKCAQEA\n-----END RSA PRIVATE KEY-----',
      'password="text-secret-789"',
      'https://img.example.org/cover.jpg?sig=bearer-secret-123&token=ok-token&password=url-pass',
    ].join('\n');

    final redacted = LogRedaction.redactText(text);
    expect(redacted, contains('Authorization: [REDACTED]'));
    expect(redacted, contains('Cookie: [REDACTED]'));
    expect(redacted, contains('password: "[REDACTED]"'));
    expect(redacted, isNot(contains('MIIEowIBAAKCAQEA')));
    expect(redacted, isNot(contains('cookie-secret-456')));
    expect(redacted, isNot(contains('text-secret-789')));
    expect(redacted, isNot(contains('url-pass')));
    // No global substring memorization: ordinary URL param is not rewritten.
    expect(
      redacted,
      contains(
        'https://img.example.org/cover.jpg?sig=bearer-secret-123&token=ok-token&password=[REDACTED]',
      ),
    );
  });

  test('AppLog omits FormatException.source and redacts fields/stack on disk and export', () async {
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

    log.error(
      'source',
      'Bearer header-secret failed on https://example.org/p?sig=keep&api_key=drop',
      fields: {
        'password': 'structured-secret',
        'url': 'https://example.org/comic/42?token=keep-token&password=bad',
        'title': 'Visible comic',
      },
      error: const FormatException(
        'Invalid JSON',
        '{"secrets":"decrypted-backup-secret"}',
        2,
      ),
      stack: StackTrace.fromString('password=stack-secret\nframe:123'),
    );
    await log.flush();

    final snapshot = (await log.snapshot()).lines.join();
    final files = await directory
        .list()
        .where((entry) => entry.path.endsWith('.jsonl'))
        .cast<File>()
        .toList();
    final disk = (await Future.wait(files.map((f) => f.readAsString()))).join();
    final exported = await (await DiagnosticsRepository(
      log,
    ).export()).readAsString();

    for (final output in [snapshot, disk, exported]) {
      for (final secret in [
        'header-secret',
        'structured-secret',
        'decrypted-backup-secret',
        'stack-secret',
        'api_key=drop',
        'password=bad',
      ]) {
        expect(output, isNot(contains(secret)), reason: secret);
      }
      expect(output, contains('Visible comic'));
      expect(output, contains('Invalid JSON'));
      expect(output, contains('frame:123'));
      expect(output, contains('sig=keep'));
      expect(output, contains('token=keep-token'));
    }
  });

  test('declared secret settings and login action values do not leak into telemetry', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final log = AppLog(console: false, verbose: true);
    addTearDown(log.close);

    final telemetry = SourceTelemetry(
      log,
      sourceId: 'fixture',
      isSecretSetting: (key) => key == 'custom',
    );
    expect(telemetry.redactSettings({'custom': 'top-secret', 'normal': 'ok'}), {
      'custom': LogRedaction.marker,
      'normal': 'ok',
    });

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
          onAction({values}) { return values.unusual; },
          onSettingChanged() {},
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
  });
}
