import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/services/sources/source_diagnostics.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/source.dart';

class _RealHttp extends HttpOverrides {}

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('business arguments retain search, pagination and image identities, not runtime payloads', () {
    final search = SourceDiagnostics.arguments('search', {
      'query': 'comic title',
      'page': 2,
      'cursor': 'page-cursor',
      'filters': {
        'genre': ['comedy'],
        'sort': 'updated',
      },
      'context': {'opaque': 'unneeded-context'},
      'headers': {'X-Custom': 'unneeded-header'},
    });
    expect(search, {
      'query': 'comic title',
      'page': 2,
      'cursor': 'page-cursor',
      'filters': {
        'genre': ['comedy'],
        'sort': 'updated',
      },
    });
    final image = SourceDiagnostics.arguments('onImageError', {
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
    });
    expect(image['page'], {'id': 'p4', 'url': 'https://example.org/page'});
    expect(image['attempt'], 2);
    expect(jsonEncode(image), isNot(contains('unneeded')));
    expect(
      SourceDiagnostics.arguments('formatTagQuery', {
        'namespace': 'artist',
        'name': 'Example',
      }),
      {'namespace': 'artist', 'name': 'Example'},
    );
    expect(
      SourceDiagnostics.arguments('addFavorite', {
        'folderId': 'f1',
        'comicIds': ['1', '2'],
      }),
      {
        'folderId': 'f1',
        'comicIds': ['1', '2'],
      },
    );
    expect(
      SourceDiagnostics.arguments('onAction', {
        'key': 'login',
        'values': {'custom': 'opaque-credential'},
      }),
      {'key': 'login'},
    );
    expect(
      SourceDiagnostics.arguments('unknownMethod', {
        'arbitrary': 'opaque-credential',
      }),
      isEmpty,
    );
  });

  test('authentication is recognized from source context, routes and login submissions', () {
    expect(
      SourceDiagnostics.authentication(Uri.parse('https://example.org/rpc'), {
        'credentialFlow': true,
      }),
      true,
    );
    expect(
      SourceDiagnostics.authentication(
        Uri.parse('https://example.org/api/login.php'),
        {},
      ),
      true,
    );
    expect(
      SourceDiagnostics.authentication(
        Uri.parse('https://example.org/rpc'),
        {},
        body: {'custom_password': 'opaque-credential'},
      ),
      true,
    );
    expect(
      SourceDiagnostics.authentication(
        Uri.parse('https://example.org/rpc'),
        {},
        body: 'username=user&password=opaque-credential',
      ),
      true,
    );
    expect(
      SourceDiagnostics.authentication(
        Uri.parse('https://example.org/comics'),
        {},
        body: {'query': 'comic title'},
      ),
      false,
    );
    expect(
      SourceDiagnostics.result('onAction', {
        'nextCursor': 'opaque-credential',
        'data': 'opaque-credential',
      }),
      isEmpty,
    );
  });

  test('headers are a small useful selection and credential presence never includes values', () {
    final headers = {
      'Accept': 'application/json',
      'Referer': 'https://example.org/comic/1',
      'Range': 'bytes=0-100',
      'Authorization': 'Bearer opaque-credential',
      'Cookie': 'session=opaque-cookie; theme=dark',
      'X-Custom': 'opaque-custom',
    };
    expect(SourceDiagnostics.headers(headers), {
      'accept': 'application/json',
      'referer': 'https://example.org/comic/1',
      'range': 'bytes=0-100',
    });
    expect(
      jsonEncode(
        SourceDiagnostics.headers({
          'Accept': {'custom': 'opaque-credential'},
        }),
      ),
      isNot(contains('opaque-credential')),
    );
    final presence = SourceDiagnostics.authPresence(headers);
    expect(presence['authorizationScheme'], 'bearer');
    expect(presence['cookieCount'], 2);
    expect(jsonEncode(presence), isNot(contains('opaque')));
    expect(
      SourceDiagnostics.headers({
        'X-Request-Id': ['request-123'],
        'Retry-After': ['5'],
        'Set-Cookie': ['opaque-cookie'],
        'X-Unneeded': ['opaque-custom'],
      }, response: true),
      {
        'x-request-id': ['request-123'],
        'retry-after': ['5'],
      },
    );
  });

  test('shape and parameter summaries exclude unknown scalar values and bound large collections', () {
    final body = {
      'query': 'comic title',
      'page': 4,
      'custom': 'opaque-credential',
    };
    final evidence = SourceDiagnostics.requestBody(
      jsonEncode(body),
      authentication: false,
    );
    expect(evidence['parameters'], {'query': 'comic title', 'page': 4});
    expect(jsonEncode(evidence), contains('custom'));
    expect(jsonEncode(evidence), isNot(contains('opaque-credential')));
    expect(SourceDiagnostics.requestBody(body, authentication: true), {
      'omitted': 'Authentication payload',
    });
    expect(body['custom'], 'opaque-credential');
    final data = {
      'items': List.generate(
        1000,
        (_) => {'id': 'opaque-item', 'title': 'unneeded-item-title'},
      ),
      'unusual': 'opaque-credential',
    };
    final structure = jsonEncode(SourceDiagnostics.structure(data));
    expect(structure, contains('1000'));
    expect(structure, contains('title'));
    expect(structure, isNot(contains('opaque')));
    expect(structure.length, lessThan(3000));
    expect(
      SourceDiagnostics.result('search', {
        'items': [1, 2],
        'totalPages': 5,
        'nextCursor': 'page-2',
      }),
      {'count': 2, 'totalPages': 5, 'nextCursor': 'page-2'},
    );
    expect(SourceDiagnostics.structure(Uint8List(1024)), {
      'type': 'binary',
      'bytes': 1024,
    });
  });

  test('failure evidence explains server errors, HTML challenges and JSON syntax without full bodies', () {
    final error = SourceDiagnostics.response(
      text: '{"code":"RATE_LIMIT","message":"Try later","data":"opaque-credential"}',
      value: {
        'code': 'RATE_LIMIT',
        'message': 'Try later',
        'data': 'opaque-credential',
      },
      contentType: 'application/json',
      status: 200,
      authentication: false,
    );
    expect(error['serverError'], {
      'code': 'RATE_LIMIT',
      'message': 'Try later',
    });
    expect(jsonEncode(error), isNot(contains('opaque-credential')));
    final page = SourceDiagnostics.response(
      text: '<html><head><title>Login required</title></head><body><input type="password" value="opaque-credential">captcha</body></html>',
      value: '',
      contentType: 'text/html',
      status: 200,
      authentication: false,
    );
    expect(page['title'], 'Login required');
    expect(page['loginForm'], true);
    expect(page['challengePage'], true);
    expect(jsonEncode(page), isNot(contains('opaque-credential')));
    final malformed = '{"items":[],"opaque":"unexpected-secret" "other":123}';
    late FormatException failure;
    try {
      jsonDecode(malformed);
    } on FormatException catch (error) {
      failure = error;
    }
    final syntax = SourceDiagnostics.response(
      text: malformed,
      value: malformed,
      contentType: 'application/json',
      status: 200,
      authentication: false,
      parseError: failure,
    );
    expect(syntax['errorOffset'], failure.offset);
    expect(syntax['syntaxExcerpt'], isNotNull);
    expect(jsonEncode(syntax), contains('opaque'));
    expect(jsonEncode(syntax), isNot(contains('unexpected-secret')));
    expect(jsonEncode(syntax), isNot(contains('123')));
    final inferred = SourceDiagnostics.response(
      text: '{"data":未加引号的凭据}',
      value: '{"data":未加引号的凭据}',
      contentType: 'application/json',
      status: 200,
      authentication: false,
    );
    expect(inferred['syntaxExcerpt'], isNotNull);
    expect(jsonEncode(inferred), isNot(contains('未加引号的凭据')));
    final hidden = SourceDiagnostics.response(
      text: malformed,
      value: malformed,
      contentType: 'application/json',
      status: 401,
      authentication: true,
      parseError: failure,
    );
    expect(hidden, {'omitted': 'Authentication payload'});
  });

  test(
    'failed host calls describe types without dumping HTML or WebView scripts',
    () async {
      final log = AppLog(console: false);
      addTearDown(log.close);
      final host = SourceHost(
        log: log,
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
    'real HTTP logs enough to reproduce a request without keeping headers or payload dumps',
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
        log: log,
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
      expect(text, isNot(contains('opaque-')));
      for (final detail in [
        'comic title',
        'request-123',
        'application/json',
        'https://example.org/catalog',
        'responseSummary',
        'fieldCount',
        'authorizationPresent',
        'cookieCount',
      ]) {
        expect(text, contains(detail), reason: detail);
      }
      expect(text, isNot(contains('requestBody')));
      expect(text, isNot(contains('responseBody')));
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
