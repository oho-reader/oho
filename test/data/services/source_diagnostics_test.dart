import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/source_telemetry.dart';
import 'package:oho/domain/source.dart';

class _RealHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('canonical source method registry covers all contract methods', () {
    expect(SourceMethod.names, equals(sourceMethods));
    for (final method in SourceMethod.values) {
      expect(method.label, isNotEmpty, reason: method.name);
      expect(SourceMethod.tryByName(method.name), method);
    }
    expect(SourceMethod.tryByName('unknownMethod'), isNull);
  });

  test('traceCall is silent on success unless verbose is enabled', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final telemetry = SourceTelemetry(log, sourceId: 'fixture');

    await telemetry.traceCall(
      'search',
      {
        'query': 'comic title',
        'page': 2,
        'context': {'opaque': 'unneeded'},
      },
      () async => {
        'items': [1, 2, 3],
      },
    );
    expect((await log.snapshot()).lines, isEmpty);

    log.verbose = true;
    await telemetry.traceCall(
      'search',
      {
        'query': 'comic title',
        'page': 2,
        'context': {'opaque': 'unneeded'},
      },
      () async => {
        'items': [1, 2, 3],
      },
    );

    final records = [
      for (final line in (await log.snapshot()).lines)
        jsonDecode(line) as Map<String, dynamic>,
    ];
    expect(records, hasLength(1));
    final record = records.single;
    expect(record['level'], 'debug');
    expect(record['tag'], 'source');
    expect(record['source'], 'fixture');
    expect(record['message'], startsWith('search ('));
    final fields = record['fields'] as Map<String, dynamic>;
    expect(fields['query'], 'comic title');
    expect(fields['page'], 2);
    expect(fields['count'], 3);
    expect(fields.containsKey('arguments'), isFalse);
    expect(jsonEncode(fields), isNot(contains('unneeded')));
  });

  test('traceCall failure and validation failure deduplicate cleanly across layers', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final telemetry = SourceTelemetry(log, sourceId: 'fixture');

    const validationError = SourceException('invalidData', 'Bad shape');
    try {
      await telemetry.traceCall('getComic', {'comicId': 'c1'}, () async {
        telemetry.recordValidationFailure(
          'getComic',
          {'id': 'c1', 'items': List.generate(50, (i) => i)},
          validationError,
          StackTrace.current,
        );
        throw validationError;
      });
    } on SourceException catch (error, stack) {
      // Upper layer calling error() with the same error instance is deduplicated.
      log.error('comic', 'Load comic failed', error: error, stack: stack);
    }

    final entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries, hasLength(1));
    expect(entries.single.level, LogLevel.error);
    expect(entries.single.message, 'getComic returned invalid data');
    expect(entries.single.fields['resultShape'], isA<Map>());
  });

  test('traceHttp is quiet on 200 unless verbose, and logs compact warning on failure', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final telemetry = SourceTelemetry(log, sourceId: 'fixture');

    await telemetry.traceHttp(
      uri: Uri.parse('https://example.org/ok?sig=abc&token=xyz'),
      method: 'GET',
      headers: const {'Authorization': 'Bearer secret-jwt', 'Cookie': 'a=b'},
      body: null,
      responseType: 'text',
      timeoutMs: 1000,
      execute: (trace) async {
        trace.recordResponseMeta(status: 200);
        return 'ok';
      },
    );
    expect((await log.snapshot()).lines, isEmpty);

    log.verbose = true;
    await telemetry.traceHttp(
      uri: Uri.parse('https://example.org/ok?sig=abc&token=xyz'),
      method: 'GET',
      headers: const {'Authorization': 'Bearer secret-jwt'},
      body: null,
      responseType: 'text',
      timeoutMs: 1000,
      execute: (trace) async {
        trace.recordResponseMeta(status: 200);
        return 'ok';
      },
    );
    var entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries, hasLength(1));
    expect(entries.single.level, LogLevel.debug);
    expect(
      entries.single.message,
      contains('GET https://example.org/ok?sig=abc&token=xyz -> 200'),
    );

    // HTTP 503 failure retains URL, diagnostic headers, and <=2048 char snippet.
    final longBody = 'ERR:${'x' * 3000}';
    await telemetry.traceHttp(
      uri: Uri.parse('https://example.org/chapter?sig=keep&token=keep2'),
      method: 'GET',
      headers: const {'Authorization': 'Bearer secret-jwt', 'Cookie': 's=1'},
      body: null,
      responseType: 'text',
      timeoutMs: 1000,
      execute: (trace) async {
        trace.recordRedirect(
          from: Uri.parse('https://example.org/chapter?sig=keep&token=keep2'),
          to: Uri.parse('https://cdn.example.org/chapter?sig=keep&token=keep2'),
          status: 302,
          method: 'GET',
          nextMethod: 'GET',
        );
        trace.recordResponseMeta(
          status: 503,
          responseHeaders: {
            'Content-Type': ['text/html'],
            'CF-Ray': ['ray-123'],
            'Set-Cookie': ['secret-cookie'],
          },
        );
        await trace.captureBodyStream(
          Stream.value(utf8.encode(longBody)),
          maxBytes: 1024 * 1024,
        );
        return longBody;
      },
    );

    entries = (await DiagnosticsRepository(log).read()).entries;
    final failure = entries.first;
    expect(failure.level, LogLevel.warning);
    expect(failure.tag, 'http');
    expect(
      failure.message,
      contains('https://example.org/chapter?sig=keep&token=keep2'),
    );
    expect(failure.message, contains('HTTP 503'));
    expect(
      failure.fields['finalUrl'],
      'https://cdn.example.org/chapter?sig=keep&token=keep2',
    );
    expect(failure.fields['headers'], {
      'content-type': 'text/html',
      'cf-ray': 'ray-123',
    });
    expect((failure.fields['response'] as String).length, lessThan(2200));
    expect(failure.text, isNot(contains('authorizationPresent')));
    expect(failure.text, isNot(contains('cookiePresent')));
    expect(failure.text, isNot(contains('credentialHeaderNames')));
    expect(failure.text, isNot(contains('secret-jwt')));
    expect(failure.text, isNot(contains('secret-cookie')));
  });

  test(
    'HTTP timeout across real host + JS runtime emits HTTP warning + source error and deduplicates upper layers',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((_) {});
      addTearDown(() => server.close(force: true));

      final log = AppLog(console: false);
      addTearDown(log.close);
      final telemetry = SourceTelemetry(log, sourceId: 'fixture');
      final host = SourceHost(
        telemetry: telemetry,
        cookies: CookieJar(),
        read: (_, _) async => null,
        write: (_, _, _) async {},
      );
      addTearDown(host.close);
      final runtime = await JsfSourceRuntime.start(r'''
      defineSource({
        readingMode: 'gallery',
        display: {fields: {}, list: {}, detail: [], capabilities: {getComic: []}},
        getGallery() { return {title: 'Test', pages: [{id: '1'}]}; },
        resolveImage() { return {url: 'https://example.org/image'}; },
        async getComic({comicId, url}, context) {
          await oho.log('Fetching comic', context, {comicId, related: context});
          return await oho.http.request({url, timeoutMs: 50}, context);
        }
      });
    ''', host.call);
      addTearDown(runtime.close);

      try {
        await telemetry.traceCall('getComic', {'comicId': 'c42'}, () async {
          return await runtime.invoke('getComic', {
            'comicId': 'c42',
            'url': 'http://127.0.0.1:${server.port}/chapter?token=keep',
          });
        });
        fail('Expected timeout');
      } on SourceException catch (error, stack) {
        expect(error.code, 'timeout');
        log.error('comic', 'Upper layer caught', error: error, stack: stack);
      }

      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries, hasLength(3));
      expect(entries.where((e) => e.level == LogLevel.error), hasLength(1));
      expect(entries.where((e) => e.level == LogLevel.warning), hasLength(1));
      expect(entries.where((e) => e.level == LogLevel.info), hasLength(1));

      final info = entries.singleWhere((e) => e.level == LogLevel.info);
      expect(info.message, 'Fetching comic');
      expect(info.fields, {'comicId': 'c42'});
      expect(info.fields.containsKey('relatedUnavailable'), isFalse);

      final warning = entries.singleWhere((e) => e.level == LogLevel.warning);
      expect(warning.tag, 'http');
      expect(warning.message, contains('token=keep'));

      final error = entries.singleWhere((e) => e.level == LogLevel.error);
      expect(error.tag, 'source');
      expect(error.fields, {'comicId': 'c42'});
    }, _RealHttp()),
  );

  test('traceCall attaches recent HTTP 200 context when source fails after parsing response', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final telemetry = SourceTelemetry(log, sourceId: 'jm');

    await expectLater(
      () => telemetry.traceCall('onAction', {'key': 'dailyCheckIn'}, () async {
        await telemetry.traceHttp(
          uri: Uri.parse('https://example.org/daily?user_id=42'),
          method: 'GET',
          headers: const {},
          body: null,
          responseType: 'text',
          timeoutMs: 1000,
          execute: (trace) async {
            trace.recordResponseMeta(
              status: 200,
              responseHeaders: const {
                'content-type': ['application/json'],
              },
            );
            await trace.captureBodyStream(
              Stream.value(utf8.encode('{"code":200,"data":[]}')),
              maxBytes: 1024,
            );
            return null;
          },
        );
        throw const SourceException('requestFailed', 'JM 未返回有效数据');
      }),
      throwsA(
        isA<SourceException>().having(
          (e) => e.message,
          'message',
          'JM 未返回有效数据',
        ),
      ),
    );

    final entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries, hasLength(1));
    final entry = entries.single;
    expect(entry.level, LogLevel.error);
    expect(entry.fields['key'], 'dailyCheckIn');
    final http = entry.fields['http'] as List<dynamic>;
    expect(http, hasLength(1));
    final call = http.single as Map<String, dynamic>;
    expect(call['method'], 'GET');
    expect(call['url'], 'https://example.org/daily?user_id=42');
    expect(call['status'], 200);
    expect(call['response'], '{"code":200,"data":[]}');
  });
}
