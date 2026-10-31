import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/source/host.dart';

void main() {
  late SourceHost host;
  late Map<String, Object?> state;
  setUp(() {
    state = {};
    host = SourceHost(
      cookies: CookieJar(),
      read: (namespace, key) async => state['$namespace/$key'],
      write: (namespace, key, value) async {
        state['$namespace/$key'] = value;
      },
    );
  });
  tearDown(() => host.close());

  test(
    'HTTP preserves headers, status, cookies, JSON, binary data and redirects',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final base = 'http://${server.address.host}:${server.port}';
      server.listen((request) async {
        if (request.uri.path == '/redirect') {
          request.response.statusCode = 302;
          request.response.headers.set('location', '$base/json');
          request.response.cookies.add(Cookie('session', 'ok'));
        } else if (request.uri.path == '/bytes') {
          request.response.add([0, 128, 255]);
        } else {
          request.response.statusCode =
              403; // Not automatically a verification error.
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'referer': request.headers.value('referer'),
              'cookie': request.cookies
                  .map((cookie) => '${cookie.name}=${cookie.value}')
                  .join(';'),
            }),
          );
        }
        await request.response.close();
      });
      final response = await host.call('http.request', {
        'url': '$base/redirect',
        'responseType': 'json',
        'headers': {'Referer': 'https://example.org/'},
      }) as Map;
      expect(response['status'], 403);
      expect((response['body'] as Map)['cookie'], contains('session=ok'));
      expect((response['body'] as Map)['referer'], 'https://example.org/');
      final bytes = await host.call('http.request', {
        'url': '$base/bytes',
        'responseType': 'bytes',
      }) as Map;
      expect(bytes['body'], Uint8List.fromList([0, 128, 255]));
    },
  );

  test('binary image responses may exceed the text response limit', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final payload = Uint8List(SourceHost.maxBodyBytes + 1)..last = 255;
    server.listen((request) async {
      request.response.add(payload);
      await request.response.close();
    });
    final url = 'http://${server.address.host}:${server.port}/page.png';
    final response = await host.call('http.request', {
      'url': url,
      'responseType': 'bytes',
    }) as Map;
    expect((response['body'] as Uint8List).length, payload.length);
    expect((response['body'] as Uint8List).last, 255);
    await expectLater(
      host.call('http.request', {'url': url}),
      throwsA(
        isA<SourceException>().having(
          (error) => error.code,
          'code',
          'limitExceeded',
        ),
      ),
    );
  });

  test('binary responses still enforce a streaming size limit', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.add(Uint8List(SourceHost.maxBinaryBodyBytes + 1));
      await request.response.close();
    });
    await expectLater(
      host.call('http.request', {
        'url': 'http://${server.address.host}:${server.port}/large.png',
        'responseType': 'bytes',
      }),
      throwsA(
        isA<SourceException>().having(
          (error) => error.code,
          'code',
          'limitExceeded',
        ),
      ),
    );
  });

  test('HTML select returns engine-independent snapshots', () async {
    final result = await host.call('html.select', {
      'html': '<a href="/comic/1">Title <b>one</b></a>',
      'selector': 'a',
    }) as List;
    expect((result.single as Map)['text'], 'Title one');
    expect(((result.single as Map)['attributes'] as Map)['href'], '/comic/1');
  });

  test('Storage is namespaced; settings are read-only to scripts', () async {
    await host.call('store.set', {
      'namespace': 'state',
      'key': 'x',
      'value': {'a': 1},
    });
    expect(await host.call('store.get', {'namespace': 'state', 'key': 'x'}), {
      'a': 1,
    });
    await host.call('store.remove', {'namespace': 'state', 'key': 'x'});
    expect(
      await host.call('store.get', {'namespace': 'state', 'key': 'x'}),
      isNull,
    );
    await expectLater(
      host.call('store.set', {'namespace': 'settings', 'key': 'x', 'value': 1}),
      throwsA(isA<SourceException>()),
    );
  });

  test('Cookie bridge obeys URL domain and source jar; native capabilities fail explicitly', () async {
    await host.call('cookies.set', {
      'url': 'https://example.org/login',
      'cookies': [
        {'name': 'session', 'value': 'one', 'httpOnly': true, 'secure': true},
      ],
    });
    expect(
      await host.call('cookies.get', {'url': 'https://example.org/'}),
      hasLength(1),
    );
    expect(
      await host.call('cookies.get', {'url': 'https://other.org/'}),
      isEmpty,
    );
    await expectLater(
      host.call('cookies.set', {
        'url': 'https://example.org',
        'cookies': [
          {'name': 'x', 'value': 'bad', 'domain': 'other.org'},
        ],
      }),
      throwsA(isA<SourceException>()),
    );
    for (final method in ['webview.open', 'image.compose']) {
      await expectLater(
        host.call(method, {'url': 'https://example.org'}),
        throwsA(
          isA<SourceException>().having(
            (error) => error.code,
            'code',
            'unsupported',
          ),
        ),
      );
    }
  });

  test('Only HTTP(S) URLs without embedded credentials are accepted', () async {
    for (final url in [
      'file:///secret',
      'javascript:alert(1)',
      'https://user:pass@example.org',
      'not-a-url',
    ]) {
      await expectLater(
        host.call('http.request', {'url': url}),
        throwsA(isA<SourceException>()),
      );
    }
  });

  test(
    'Closing cancels network requests and refuses further host calls',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((_) {});
      final request = expectLater(
        host.call('http.request', {
          'url': 'http://${server.address.host}:${server.port}',
        }),
        throwsA(isA<SourceException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await host.close();
      await request;
      await expectLater(
        host.call('store.get', {'namespace': 'state', 'key': 'x'}),
        throwsA(isA<SourceException>()),
      );
    },
  );
}
