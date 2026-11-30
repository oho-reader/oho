import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/services/sources/source_telemetry.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/source.dart';

class _RealHttp extends HttpOverrides {}

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<Map<String, dynamic>>> recordsOf(AppLog log) async => [
    for (final line in (await log.snapshot()).lines)
      jsonDecode(line) as Map<String, dynamic>,
  ];

  test(
    'canonical source method registry covers all contract methods with labels',
    () {
      expect(SourceMethod.names, equals(sourceMethods));
      for (final method in SourceMethod.values) {
        expect(method.label, isNotEmpty, reason: method.name);
        expect(SourceMethod.tryByName(method.name), method);
      }
      expect(SourceMethod.tryByName('unknownMethod'), isNull);
      expect(SourceMethod.resolveImage.routine, isTrue);
      expect(SourceMethod.getComic.routine, isFalse);
    },
  );

  test('business arguments retain search, pagination and image identities, not runtime payloads', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final telemetry = SourceTelemetry(
      log,
      sourceId: 'fixture',
      sourceName: 'Fixture',
    );
    await telemetry.traceCall('search', {
      'query': 'comic title',
      'page': 2,
      'cursor': 'page-cursor',
      'filters': {
        'genre': ['comedy'],
        'sort': 'updated',
      },
      'context': {'opaque': 'unneeded-context'},
      'headers': {'X-Custom': 'unneeded-header'},
    }, () async => null);
    await telemetry.traceCall('onImageError', {
      'comicId': 'c1',
      'chapterId': 'ch2',
      'pageIndex': 3,
      'attempt': 2,
      'page': {
        'id': 'p4',
        'url': 'https://example.org/page',
        'context': 'unneeded-page-context',
      },
      'request': {
        'headers': {'X-Custom': 'unneeded-request'},
      },
    }, () async => null);
    await telemetry.traceCall('formatTagQuery', {
      'namespace': 'artist',
      'name': 'Example',
    }, () async => null);
    await telemetry.traceCall('addFavorite', {
      'folderId': 'f1',
      'comicIds': ['1', '2'],
    }, () async => null);
    await telemetry.traceCall(
      'onAction',
      {
        'key': 'login',
        'values': {'custom': 'opaque-credential'},
      },
      () async => {
        'nextCursor': 'opaque-credential',
        'data': 'opaque-credential',
      },
    );
    await telemetry.traceCall('unknownMethod', {
      'arbitrary': 'opaque-credential',
    }, () async => null);

    final completed = (await recordsOf(log))
        .where((r) => r['event'] == 'call_completed')
        .toList();
    Map<String, dynamic> fieldsFor(String method) =>
        completed.firstWhere(
              (r) => (r['fields'] as Map)['method'] == method,
            )['fields']
            as Map<String, dynamic>;

    expect(fieldsFor('search')['arguments'], {
      'query': 'comic title',
      'page': 2,
      'cursor': 'page-cursor',
      'filters': {
        'genre': ['comedy'],
        'sort': 'updated',
      },
    });
    final imageArgs = fieldsFor('onImageError')['arguments'] as Map;
    expect(imageArgs['page'], {'id': 'p4', 'url': 'https://example.org/page'});
    expect(imageArgs['attempt'], 2);
    expect(jsonEncode(imageArgs), isNot(contains('unneeded')));
    expect(fieldsFor('formatTagQuery')['arguments'], {
      'namespace': 'artist',
      'name': 'Example',
    });
    expect(fieldsFor('addFavorite')['arguments'], {
      'folderId': 'f1',
      'comicIds': ['1', '2'],
    });
    final actionFields = fieldsFor('onAction');
    expect(actionFields['arguments'], {'key': 'login'});
    expect(actionFields['nextCursor'], isNull);
    expect(fieldsFor('unknownMethod')['arguments'], isNull);
    expect(jsonEncode(completed), isNot(contains('opaque-credential')));
  });

  test('authentication is recognized from source context, routes and login submissions', () async {
    Future<Map<String, dynamic>> runRequest(
      Uri uri, {
      Map<String, Object?> context = const {},
      Object? body,
    }) async {
      final log = AppLog(console: false);
      addTearDown(log.close);
      final telemetry = SourceTelemetry(log);
      await log.withContext(
        context,
        () => telemetry.traceHttp(
          uri: uri,
          method: 'POST',
          headers: const {},
          body: body,
          responseType: 'text',
          timeoutMs: 1000,
          execute: (trace) async {
            trace.recordResponseMeta(status: 200);
            return 'ok';
          },
        ),
      );
      return (await recordsOf(log))
              .singleWhere((r) => r['event'] == 'request_finished')['fields']
          as Map<String, dynamic>;
    }

    expect(
      (await runRequest(
        Uri.parse('https://example.org/rpc'),
        context: {'credentialFlow': true},
        body: {'custom': 'opaque'},
      ))['requestBody'],
      {'omitted': 'Authentication payload'},
    );
    expect(
      (await runRequest(
        Uri.parse('https://example.org/api/login.php'),
        body: {'user': 'alice'},
      ))['requestBody'],
      {'omitted': 'Authentication payload'},
    );
    expect(
      (await runRequest(
        Uri.parse('https://example.org/rpc'),
        body: {'custom_password': 'opaque-credential'},
      ))['requestBody'],
      {'omitted': 'Authentication payload'},
    );
    expect(
      (await runRequest(
        Uri.parse('https://example.org/rpc'),
        body: 'username=user&password=opaque-credential',
      ))['requestBody'],
      {'omitted': 'Authentication payload'},
    );
    expect(
      (await runRequest(
        Uri.parse('https://example.org/comics'),
        body: {'query': 'comic title'},
      ))['requestBody'],
      {'query': 'comic title'},
    );
  });

  test('headers are a small useful selection and credential presence never includes values', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final telemetry = SourceTelemetry(log);
    await telemetry.traceHttp(
      uri: Uri.parse('https://example.org/comics'),
      method: 'GET',
      headers: {
        'Accept': 'application/json',
        'Referer': 'https://example.org/comic/1',
        'Range': 'bytes=0-100',
        'Authorization': 'Bearer opaque-credential',
        'Cookie': 'session=opaque-cookie; theme=dark',
        'X-Custom': 'opaque-custom',
      },
      body: null,
      responseType: 'text',
      timeoutMs: 1000,
      execute: (trace) async {
        trace.recordResponseMeta(
          status: 200,
          responseHeaders: {
            'X-Request-Id': ['request-123'],
            'Retry-After': ['5'],
            'Set-Cookie': ['opaque-cookie'],
            'X-Unneeded': ['opaque-custom'],
          },
        );
        return 'ok';
      },
    );
    final finished =
        (await recordsOf(log))
                .singleWhere((r) => r['event'] == 'request_finished')['fields']
            as Map<String, dynamic>;
    expect(finished['requestHeaders'], {
      'accept': 'application/json',
      'referer': 'https://example.org/comic/1',
      'range': 'bytes=0-100',
    });
    expect(finished['authorizationScheme'], 'bearer');
    expect(finished['cookieCount'], 2);
    expect(finished['responseHeaders'], {
      'x-request-id': ['request-123'],
      'retry-after': ['5'],
    });
    expect(jsonEncode(finished), isNot(contains('opaque')));
  });

  test(
    'source metadata bounds large collections without copying runtime payloads',
    () async {
      final log = AppLog(console: false);
      addTearDown(log.close);
      final telemetry = SourceTelemetry(log);
      final data = {
        'items': List.generate(
          1000,
          (_) => {'id': 'opaque-item', 'title': 'unneeded-item-title'},
        ),
        'unusual': 'opaque-credential',
      };
      telemetry.recordValidationFailure(
        'search',
        data,
        const SourceException('invalidData', 'Invalid shape'),
        StackTrace.current,
      );
      await telemetry.traceCall(
        'search',
        const {'query': 'demo'},
        () async => {
          'items': [1, 2],
          'totalPages': 5,
          'nextCursor': 'page-2',
        },
      );
      await telemetry.traceCall('transformImage', {
        'bytes': Uint8List(1024),
        'context': {'mode': 'descramble'},
      }, () async => Uint8List(1024));

      final records = await recordsOf(log);
      final validation =
          records.singleWhere(
                (r) => r['event'] == 'result_validation_failed',
              )['fields']
              as Map<String, dynamic>;
      final structure = jsonEncode(validation['resultStructure']);
      expect(structure, contains('1000'));
      expect(structure, contains('title'));
      expect(structure, isNot(contains('opaque')));
      expect(structure.length, lessThan(3000));

      final searchDone =
          records.singleWhere(
                (r) =>
                    r['event'] == 'call_completed' &&
                    (r['fields'] as Map)['method'] == 'search',
              )['fields']
              as Map<String, dynamic>;
      expect(searchDone['count'], 2);
      expect(searchDone['totalPages'], 5);
      expect(searchDone['nextCursor'], 'page-2');

      final transformDone =
          records.singleWhere(
                (r) =>
                    r['event'] == 'call_completed' &&
                    (r['fields'] as Map)['method'] == 'transformImage',
              )['fields']
              as Map<String, dynamic>;
      expect((transformDone['arguments'] as Map)['inputStructure'], {
        'type': 'binary',
        'bytes': 1024,
      });
      expect(transformDone['bytes'], 1024);
    },
  );

  for (final response in [
    (
      name: 'JSON',
      type: 'json',
      body: '{"items":[{"title":"Actual title","score":4.5}],"token":"body-secret"}',
      fails: false,
    ),
    (
      name: 'malformed JSON',
      type: 'json',
      body: '{"items":[{"title":"Actual title","score":4.5}],"token":"body-secret" broken}',
      fails: true,
    ),
    (
      name: 'HTML',
      type: 'text',
      body: '<html><body><h1>Actual title</h1><input name="password" value="body-secret"></body></html>',
      fails: false,
    ),
    (
      name: 'plain text',
      type: 'text',
      body: 'Actual title: unexpected endpoint /api/comic/42',
      fails: false,
    ),
    (
      name: 'binary',
      type: 'bytes',
      body: 'unlogged binary bytes',
      fails: false,
    ),
    (
      name: 'oversized text',
      type: 'text',
      body: 'Actual title${'中' * (600 * 1024)}tail-marker',
      fails: false,
    ),
  ]) {
    test(
      'HTTP ${response.name} body is attached to the business outcome, not summarized',
      () => HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          request.response.write(response.body);
          await request.response.close();
        });
        addTearDown(() => server.close(force: true));
        final directory = await Directory.systemTemp.createTemp(
          'oho-http-body-',
        );
        addTearDown(() => directory.delete(recursive: true));
        var log = AppLog(console: false, debugBuild: false);
        addTearDown(() => log.close());
        await log.start(directory: directory);
        final host = SourceHost(
          telemetry: SourceTelemetry(log),
          cookies: CookieJar(),
          read: (_, _) async => null,
          write: (_, _, _) async {},
        );
        addTearDown(host.close);
        final work = log.run(
          'comic',
          'load_details',
          () => host.call('http.request', {
            'url': 'http://127.0.0.1:${server.port}/comic',
            'responseType': response.type,
          }),
        );
        if (response.fails) {
          await expectLater(work, throwsA(isA<SourceException>()));
        } else {
          await work;
        }
        final entry = (await DiagnosticsRepository(log).read()).entries.single;
        expect(entry.level, response.fails ? LogLevel.error : LogLevel.info);
        final request = entry.evidence.singleWhere(
          (e) => e.event == 'request_finished',
        );
        expect(request.parent, entry.operation);
        expect(
          request.level,
          response.fails ? LogLevel.warning : LogLevel.trace,
        );
        final body = request.fields['responseBody'];
        if (response.type == 'bytes') {
          expect(body, {'omitted': 'Binary payload'});
          expect(entry.rawText, isNot(contains(response.body)));
        } else if (response.name == 'oversized text') {
          final truncated = body as Map;
          expect(truncated['truncated'], isTrue);
          expect(truncated['originalBytes'], utf8.encode(response.body).length);
          expect(truncated['head'], startsWith('Actual title'));
          expect(truncated['tail'], endsWith('tail-marker'));
          expect(truncated['headRange'], isNotNull);
          expect(truncated['tailRange'], isNotNull);
        } else {
          expect(body, contains('Actual title'));
          expect(body, isNot(contains('body-secret')));
          if (response.name.contains('JSON')) expect(body, contains('4.5'));
          if (response.body.contains('body-secret')) {
            expect(body, contains('REDACTED'));
          }
          if (response.name == 'plain text') expect(body, response.body);
        }
        expect(entry.rawText, isNot(contains('responseSummary')));
        expect(entry.rawText, isNot(contains('syntaxExcerpt')));
        if (response.fails) {
          await log.close();
          log = AppLog(console: false, debugBuild: false);
          await log.start(directory: directory);
          final restored = (await DiagnosticsRepository(
            log,
          ).read()).entries.singleWhere((e) => e.scope == 'comic');
          expect(restored.event, 'load_details_failed');
          expect(restored.rawText, contains('Actual title'));
          expect(restored.rawText, isNot(contains('body-secret')));
        }
      }, _RealHttp()),
    );
  }

  test(
    'timed-out HTTP retains the received body prefix and marks it incomplete',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.bufferOutput = false;
        request.response.write('Actual partial body: upstream stalled');
        await request.response.flush();
      });
      addTearDown(() => server.close(force: true));
      final log = AppLog(console: false, debugBuild: false);
      addTearDown(log.close);
      final host = SourceHost(
        telemetry: SourceTelemetry(log),
        cookies: CookieJar(),
        read: (_, _) async => null,
        write: (_, _, _) async {},
      );
      addTearDown(host.close);
      await expectLater(
        log.run(
          'comic',
          'load_details',
          () => host.call('http.request', {
            'url': 'http://127.0.0.1:${server.port}/comic',
            'timeoutMs': 500,
          }),
        ),
        throwsA(isA<SourceException>()),
      );
      final entry = (await DiagnosticsRepository(log).read()).entries.single;
      final response = entry.evidence.singleWhere(
        (e) => e.event == 'request_finished',
      );
      expect(
        response.fields['responseBody'],
        'Actual partial body: upstream stalled',
        reason: response.raw,
      );
      expect(response.fields['responseIncomplete'], isTrue);
      expect(response.fields['responseBytes'], greaterThan(0));
    }, _RealHttp()),
  );

  test(
    'failed host calls describe types without dumping HTML or WebView scripts',
    () async {
      final log = AppLog(console: false);
      addTearDown(log.close);
      final host = SourceHost(
        telemetry: SourceTelemetry(log),
        cookies: CookieJar(),
        read: (_, _) async => null,
        write: (_, _, _) async {},
      );
      addTearDown(host.close);
      await expectLater(
        host.call('html.select', {
          'html': '<input value="opaque-html">',
          'selector': 123,
        }),
        throwsA(isA<SourceException>()),
      );
      await expectLater(
        host.call('webview.open', {
          'url': 'https://example.org/page',
          'completionScript': 'opaque-script',
        }),
        throwsA(isA<SourceException>()),
      );
      final text = (await log.snapshot()).lines.join();
      expect(text, isNot(contains('opaque-')));
      expect(text, contains('inputStructure'));
      expect(text, contains('html'));
      expect(text, contains('selector'));
      expect(text, contains('number'));
      expect(text, contains('https://example.org/page'));
    },
  );

  test(
    'real HTTP retains actual request and response bodies while removing credentials',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        expect(
          request.headers.value('authorization'),
          'Bearer opaque-authorization',
        );
        expect(request.headers.value('x-custom'), 'opaque-header');
        expect(jsonDecode(await utf8.decoder.bind(request).join()), {
          'query': 'comic title',
          'page': 2,
          'custom': 'opaque-request',
        });
        request.response.headers.contentType = ContentType.json;
        request.response.headers.set('X-Request-Id', 'request-123');
        request.response.headers.set('X-Unneeded', 'opaque-response-header');
        request.response.cookies.add(
          Cookie('session', 'opaque-response-cookie'),
        );
        request.response.write(
          jsonEncode({
            'code': 0,
            'data': {
              'items': [
                {'id': 'opaque-item', 'title': 'opaque-title'},
              ],
            },
            'unusual': 'opaque-response',
            'accessToken': 'opaque-response-token',
            'headerEcho': 'opaque-authorization',
            'clientCookieEcho': 'opaque-request-cookie',
            'serverCookieEcho': 'opaque-response-cookie',
          }),
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      final log = AppLog(console: false);
      addTearDown(log.close);
      final jar = CookieJar();
      final uri = Uri.parse('http://127.0.0.1:${server.port}/search');
      await jar.saveFromResponse(uri, [
        Cookie('session', 'opaque-request-cookie'),
      ]);
      final host = SourceHost(
        telemetry: SourceTelemetry(log),
        cookies: jar,
        read: (_, _) async => null,
        write: (_, _, _) async {},
      );
      addTearDown(host.close);
      final response = await host.call('http.request', {
        'url': uri.toString(),
        'method': 'POST',
        'responseType': 'json',
        'headers': {
          'Authorization': 'Bearer opaque-authorization',
          'X-Custom': 'opaque-header',
          'Content-Type': 'application/json',
          'Referer': 'https://example.org/catalog',
        },
        'body': jsonEncode({
          'query': 'comic title',
          'page': 2,
          'custom': 'opaque-request',
        }),
      }) as Map;
      expect((response['body'] as Map)['unusual'], 'opaque-response');
      final text = (await log.snapshot()).lines.join();
      for (final credential in [
        'opaque-authorization',
        'opaque-header',
        'opaque-response-header',
        'opaque-response-cookie',
        'opaque-request-cookie',
        'opaque-response-token',
      ]) {
        expect(text, isNot(contains(credential)));
      }
      for (final detail in [
        'comic title',
        'request-123',
        'application/json',
        'https://example.org/catalog',
        'requestBody',
        'responseBody',
        'opaque-item',
        'opaque-title',
        'opaque-response',
        'opaque-request',
        'REDACTED',
        'authorizationPresent',
        'cookieCount',
      ]) {
        expect(text, contains(detail), reason: detail);
      }
      expect(text, isNot(contains('requestSummary')));
      expect(text, isNot(contains('responseSummary')));
    }, _RealHttp()),
  );

  test(
    'source calls retain validation structure and propagate authentication suppression across JavaScript awaits',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          '{"message":"opaque-response-credential","data":"opaque-response-credential"}',
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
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
        '''
        defineSource({
          readingMode: 'gallery',
          display: {fields: {}, list: {}, detail: [], capabilities: {getComic: []}},
          getComic({comicId}) {return {id: 'different-comic', title: 99, custom: 'opaque-invalid-result'};},
          getGallery() {return {title: 'Gallery', pages: [{id: '1'}]};},
          resolveImage() {return {url: 'https://example.org/image'};},
          async onAction({values}, context) {
            await oho.crypto.encode('delay');
            return (await oho.http.request({url: 'http://127.0.0.1:${server.port}/rpc', method: 'POST', body: {custom: values.custom}, responseType: 'json'}, context)).body;
          }
        });
      ''',
        store: SourcesStore(database),
        secrets: _Secrets(),
        cookies: CookieJar(),
        runtimeFactory: JsfSourceRuntime.start,
        log: log,
      );
      addTearDown(source.close);
      await expectLater(
        source.call('getComic', {
          'comicId': 'comic-1',
          'unusual': 'opaque-argument',
        }),
        throwsA(isA<SourceException>()),
      );
      final result = await source.call('onAction', {
        'key': 'login',
        'values': {'custom': 'opaque-request-credential'},
      }) as Map;
      expect(result['data'], 'opaque-response-credential');
      final text = (await log.snapshot()).lines.join();
      expect(text, isNot(contains('opaque-')));
      expect(text, contains('result_validation_failed'));
      expect(text, contains('comic-1'));
      expect(text, contains('different-comic'));
      expect(text, contains('number'));
      expect(text, contains('Authentication payload'));
      expect((await DiagnosticsRepository(log).read()).entries, isNotEmpty);
    }, _RealHttp()),
  );
}
