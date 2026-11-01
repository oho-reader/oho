import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/sources/api.dart';

import '../../support/ui_source.dart';

void main() {
  for (final status in [500, 502, 400, 401, 403, 404, 410, 429]) {
    test('Image HTTP $status has bounded transport-only recovery', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      final received = <String>[];
      server.listen((request) async {
        requests++;
        received.add(request.headers.value('x-replacement') ?? 'initial');
        request.response.statusCode = status;
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      final url = 'http://127.0.0.1:${server.port}/image';
      final runtime = UiSourceRuntime();
      runtime.declaration['methods'] = [
        ...runtime.description['methods'] as List,
        'onImageError',
      ];
      runtime.handlers['resolveImage'] = (_) => {
        'url': url,
        'retryContext': {'nl': 'opaque'},
      };
      runtime.handlers['onImageError'] = (args) {
        final request = args['request'] as Map;
        expect((request['retryContext'] as Map)['nl'], 'opaque');
        expect(args.containsKey('chapterId'), false);
        return {
          'url': request['url'],
          'headers': {'x-replacement': '${args['attempt']}'},
        };
      };
      final h = await UiSourceHarness.create(runtime: runtime);
      addTearDown(h.close);
      final plugin = await h.sources.load('example.demo');
      await expectLater(
        plugin.readImage({
          'comicId': 'book',
          'pageIndex': 0,
          'page': {'id': 'p'},
        }),
        throwsA(isA<SourceException>()),
      );
      final hooks = runtime.calls.where((c) => c.$1 == 'onImageError').toList();
      expect(runtime.calls.where((c) => c.$1 == 'resolveImage'), hasLength(1));
      expect(hooks.map((c) => c.$2['attempt']), status >= 500 ? [1, 2, 3] : []);
      expect(requests, status >= 500 ? 4 : 1);
      expect(
        received,
        status >= 500 ? ['initial', '1', '2', '3'] : ['initial'],
      );
    });
  }

  test('Replacement succeeds; null stops with original; missing hook and cover never recover', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = request.uri.path == '/good' ? 200 : 503;
      request.response.add([1, 2, 3]);
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final runtime = UiSourceRuntime();
    runtime.declaration['methods'] = [
      ...runtime.description['methods'] as List,
      'onImageError',
    ];
    runtime.handlers['resolveImage'] = (_) => {'url': '$base/bad'};
    runtime.handlers['onImageError'] = (_) => {'url': '$base/good'};
    final h = await UiSourceHarness.create(runtime: runtime);
    addTearDown(h.close);
    final plugin = await h.sources.load('example.demo');
    expect(await plugin.readImage({'comicId': 'b'}), [1, 2, 3]);
    runtime.calls.clear();
    runtime.handlers['onImageError'] = (_) => null;
    await expectLater(
      plugin.readImage({'comicId': 'b'}),
      throwsA(
        isA<SourceException>().having(
          (e) => e.message,
          'original',
          'Image HTTP 503',
        ),
      ),
    );
    expect(runtime.calls.where((c) => c.$1 == 'onImageError'), hasLength(1));
    runtime.calls.clear();
    await expectLater(
      plugin.readCover('$base/bad'),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      plugin.readThumbnail({'url': '$base/bad'}),
      throwsA(isA<SourceException>()),
    );
    expect(runtime.calls.where((c) => c.$1 == 'onImageError'), isEmpty);
    runtime.declaration['methods'] = (runtime.description['methods'] as List)
        .where((m) => m != 'onImageError')
        .toList();
    runtime.calls.clear();
    await expectLater(
      plugin.readImage({'comicId': 'b'}),
      throwsA(isA<SourceException>()),
    );
    expect(runtime.calls.map((c) => c.$1), ['resolveImage']);
  });

  test('Network recovery and thumbnail transport keep source headers/cookies without calling body hooks', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = <(String?, String?)>[];
    server.listen((request) async {
      received.add((
        request.headers.value('x-source'),
        request.headers.value('cookie'),
      ));
      request.response.cookies.add(
        Cookie('session', 'source-cookie')..path = '/',
      );
      request.response.add([7]);
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close(force: true);
    final runtime = UiSourceRuntime();
    runtime.declaration['methods'] = [
      ...runtime.description['methods'] as List,
      'onImageError',
    ];
    runtime.handlers['resolveImage'] = (_) => {
      'url': 'http://127.0.0.1:$port/',
    };
    runtime.handlers['onImageError'] = (args) {
      expect((args['error'] as Map)['code'], 'networkError');
      return {
        'url': 'http://127.0.0.1:${server.port}/',
        'headers': {'x-source': 'body'},
      };
    };
    final h = await UiSourceHarness.create(runtime: runtime);
    addTearDown(h.close);
    final plugin = await h.sources.load('example.demo');
    expect(await plugin.readImage({'comicId': 'b'}), [7]);
    runtime.calls.clear();
    expect(
      await plugin.readThumbnail({
        'url': 'http://127.0.0.1:${server.port}/',
        'headers': {'x-source': 'thumb'},
      }),
      [7],
    );
    expect(received.last.$1, 'thumb');
    expect(received.last.$2, contains('session=source-cookie'));
    expect(runtime.calls, isEmpty);
  });

  test('Resolve errors, classified hook errors and invalid replacement do not replay resolution', () async {
    final runtime = UiSourceRuntime();
    runtime.declaration['methods'] = [
      ...runtime.description['methods'] as List,
      'onImageError',
    ];
    runtime.handlers['resolveImage'] = (_) =>
        throw const SourceException('loginRequired', 'login');
    runtime.handlers['onImageError'] = (_) => throw StateError('must not run');
    final h = await UiSourceHarness.create(runtime: runtime);
    addTearDown(h.close);
    final plugin = await h.sources.load('example.demo');
    await expectLater(
      plugin.readImage({}),
      throwsA(
        isA<SourceException>().having((e) => e.code, 'code', 'loginRequired'),
      ),
    );
    expect(runtime.calls.map((c) => c.$1), ['resolveImage']);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = 500;
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    runtime.handlers['resolveImage'] = (_) => {
      'url': 'http://127.0.0.1:${server.port}/',
    };
    runtime.handlers['onImageError'] = (_) => {'url': 'file:///bad'};
    await expectLater(
      plugin.readImage({}),
      throwsA(
        isA<SourceException>().having((e) => e.code, 'code', 'invalidData'),
      ),
    );
    runtime.handlers['onImageError'] = (_) =>
        throw const SourceException('quotaExceeded', 'quota');
    await expectLater(
      plugin.readImage({}),
      throwsA(
        isA<SourceException>().having((e) => e.code, 'code', 'quotaExceeded'),
      ),
    );
  });
}
