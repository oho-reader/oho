import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/source.dart';

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _script = r'''
defineSource({
  display: {fields: {}, list: {}, detail: [], capabilities: {getComic: []}},
  getComic({comicId}) { return {id: comicId, title: 'Comic', fields: {}, chapters: []}; },
  getChapter() { return {title: 'Chapter', pages: [{id: '1'}]}; },
  resolveImage() { return {url: 'https://example.invalid/1.jpg'}; },
});
''';

Future<SourceInstance> _createSource(List<Duration> delays) async {
  final database = AppDatabase.withExecutor(NativeDatabase.memory());
  addTearDown(database.close);
  final instance = await SourceInstance.create(
    const SourceManifest({
      'id': 'fixture',
      'name': 'Fixture',
      'version': '0.1.0',
      'apiVersion': 1,
    }),
    _script,
    store: SourcesStore(database),
    secrets: _Secrets(),
    cookies: CookieJar(),
    runtimeFactory: JsfSourceRuntime.start,
    coverRetryDelay: (delay) async => delays.add(delay),
  );
  addTearDown(instance.close);
  return instance;
}

void main() {
  test('readCover semaphore prevents slow request from head-of-line blocking fast requests', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    final slowStarted = Completer<void>();
    final releaseSlow = Completer<void>();
    server.listen((request) async {
      if (request.uri.path == '/slow') {
        if (!slowStarted.isCompleted) slowStarted.complete();
        await releaseSlow.future;
      }
      request.response.statusCode = 200;
      request.response.add([1, 2, 3]);
      await request.response.close();
    });

    final delays = <Duration>[];
    final source = await _createSource(delays);
    final base = 'http://127.0.0.1:${server.port}';

    final slow = source.readCover('$base/slow');
    await slowStarted.future;

    final fast = await Future.wait([
      for (var i = 0; i < 4; i++) source.readCover('$base/fast-$i'),
    ]).timeout(const Duration(seconds: 3));
    expect(fast, hasLength(4));
    expect(fast.every((bytes) => bytes.length == 3), isTrue);

    releaseSlow.complete();
    expect(await slow, [1, 2, 3]);
  });

  for (final transientStatus in [503, 429]) {
    test(
      'readCover retries transient HTTP $transientStatus and succeeds',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        var attempts = 0;
        server.listen((request) async {
          attempts++;
          if (attempts < 3) {
            request.response.statusCode = transientStatus;
          } else {
            request.response.statusCode = 200;
            request.response.add([9, 8, 7]);
          }
          await request.response.close();
        });

        final delays = <Duration>[];
        final source = await _createSource(delays);
        final bytes = await source.readCover(
          'http://127.0.0.1:${server.port}/cover',
        );
        expect(bytes, [9, 8, 7]);
        expect(attempts, 3);
        expect(delays, [
          const Duration(milliseconds: 300),
          const Duration(milliseconds: 600),
        ]);
      },
    );
  }

  for (final permanentStatus in [403, 404]) {
    test(
      'readCover fails immediately on permanent HTTP $permanentStatus',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        var attempts = 0;
        server.listen((request) async {
          attempts++;
          request.response.statusCode = permanentStatus;
          await request.response.close();
        });

        final delays = <Duration>[];
        final source = await _createSource(delays);
        await expectLater(
          source.readCover('http://127.0.0.1:${server.port}/cover'),
          throwsA(
            isA<ImageHttpException>().having(
              (e) => e.status,
              'status',
              permanentStatus,
            ),
          ),
        );
        expect(attempts, 1);
        expect(delays, isEmpty);
      },
    );
  }
}
