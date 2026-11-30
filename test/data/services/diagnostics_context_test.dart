import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:drift/native.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/data/services/sources/secrets.dart';
import 'package:oho/data/stores/sources_store.dart';
import 'package:oho/domain/source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/log_value.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/data/services/sources/source_telemetry.dart';

class _RealHttp extends HttpOverrides {}

class _Secrets implements SourceSecrets {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('explicit source contexts preserve concurrent HTTP attribution across awaits', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final bothStarted = Completer<void>();
    var started = 0;
    final runtime = await JsfSourceRuntime.start(
      r'''
      defineSource({
        readingMode: 'gallery',
        display: {fields: {}, list: {}, detail: [], capabilities: {getComic: []}},
        async getComic({comicId}, context) {
          await oho.http.request({url: 'https://example.org/' + comicId + '/first'}, context);
          await oho.http.request({url: 'https://example.org/' + comicId + '/second'}, context);
          await oho.log('Finished ' + comicId, context);
          return comicId;
        },
        getGallery() { return {title: 'Test', pages: [{id: '1'}]}; },
        resolveImage() { return {url: 'https://example.org/image'}; }
      });
    ''',
      (method, args) async {
        if (method == 'http.request') {
          started++;
          if (started == 2) bothStarted.complete();
          if (started <= 2) await bothStarted.future;
          log.record(
            LogLevel.info,
            'http',
            'request_finished',
            fields: {...args, 'status': 200},
          );
          return {'status': 200};
        }
        log.record(
          LogLevel.info,
          'source',
          'script_message',
          message: '${args['message']}',
        );
        return null;
      },
    );
    addTearDown(runtime.close);
    await Future.wait([
      for (final comic in ['a', 'b'])
        log.run(
          'comic',
          'load_details',
          () => runtime.invoke('getComic', {'comicId': comic}),
          fields: {'comicId': comic, 'comicTitle': 'Comic $comic'},
        ),
    ]).timeout(const Duration(seconds: 10));
    final entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries, hasLength(2));
    for (final entry in entries) {
      final comic = entry.fields['comicId'];
      expect(entry.heading, 'Load comic details completed');
      expect(entry.evidence.where((e) => e.scope == 'http'), hasLength(2));
      expect(entry.text, contains('https://example.org/$comic/first'));
      expect(entry.text, contains('https://example.org/$comic/second'));
      expect(
        entry.text,
        isNot(contains('https://example.org/${comic == 'a' ? 'b' : 'a'}/')),
      );
      expect(entry.text, isNot(contains('oldest first')));
    }
  });

  test('shared source work supplies evidence to both operations without merging their outcomes', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    final released = Completer<void>();
    final runtime = await JsfSourceRuntime.start(
      r'''
      let pending, owner;
      async function shared(context) {
        if (pending) {
          await oho.log('Reusing gallery data', context, {related: owner, cacheHit: true});
          return pending;
        }
        owner = context;
        pending = oho.http.request({url: 'https://example.org/shared-gallery'}, context);
        return pending;
      }
      defineSource({
        readingMode: 'gallery',
        display: {fields: {}, list: {}, detail: [], capabilities: {getComic: [], getRecommendations: []}},
        async getComic(args, context) {return shared(context);},
        async getRecommendations(args, context) {return shared(context);},
        getGallery() {return {title: 'Gallery', pages: [{id: '1'}]};},
        resolveImage() {return {url: 'https://example.org/image'};}
      });
    ''',
      (method, args) async {
        if (method == 'http.request') {
          log.record(
            LogLevel.info,
            'http',
            'request_finished',
            fields: {...args, 'status': 200},
          );
          await released.future;
          return {'data': 'shared-result'};
        }
        log.record(
          LogLevel.info,
          'source',
          'script_message',
          message: '${args['message']}',
          fields: Map<String, Object?>.from(args['fields'] as Map),
        );
        released.complete();
        return null;
      },
    );
    addTearDown(runtime.close);
    await Future.wait([
      log.run('comic', 'load_details', () => runtime.invoke('getComic', {})),
      log.run(
        'comic',
        'load_recommendations',
        () => runtime.invoke('getRecommendations', {}),
      ),
    ]).timeout(const Duration(seconds: 10));
    final entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries, hasLength(2));
    final owner = entries.firstWhere(
      (e) => e.heading == 'Load comic details completed',
    );
    final consumer = entries.firstWhere(
      (e) => e.heading == 'Load recommendations completed',
    );
    expect(owner.supportingEvidence, isEmpty);
    expect(consumer.supportingEvidence, isNotEmpty);
    expect(consumer.rawText, contains('https://example.org/shared-gallery'));
    expect(consumer.timeline, contains('Shared work evidence'));
    expect(consumer.summary, contains('Includes shared work evidence'));
    expect(owner.text, isNot(contains('load_recommendations')));
  });

  test(
    'HTTP retains debug evidence but removes authentication headers',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        expect(request.headers.value('authorization'), 'Bearer actual-token');
        expect(
          await utf8.decoder.bind(request).join(),
          '{"input":"reproduce-me"}',
        );
        request.response.cookies.add(Cookie('session', 'server-cookie-secret'));
        request.response.headers.set('X-Request-Id', 'server-request-id');
        request.response.headers.set('X-Diagnostic', 'unneeded-header-value');
        request.response.write('invalid JSON with useful details');
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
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
        log.run(
          'comic',
          'load_details',
          () => host.call('http.request', {
            'url': 'http://127.0.0.1:${server.port}/comic?query=exact-input',
            'method': 'POST',
            'headers': {'Authorization': 'Bearer actual-token'},
            'body': '{"input":"reproduce-me"}',
            'responseType': 'json',
          }),
        ),
        throwsA(anything),
      );
      final entry = (await DiagnosticsRepository(log).read()).entries.single;
      expect(entry.rawText, contains('exact-input'));
      expect(entry.rawText, isNot(contains('actual-token')));
      expect(entry.rawText, isNot(contains('server-cookie-secret')));
      expect(entry.rawText, contains('reproduce-me'));
      expect(entry.rawText, contains('server-request-id'));
      expect(entry.rawText, isNot(contains('unneeded-header-value')));
      expect(entry.rawText, contains('invalid JSON with useful details'));
      expect(entry.rawText, contains('Unexpected character'));
      expect(entry.rawText, contains('errorOffset'));
      expect(entry.rawText, contains('authorizationPresent'));
      expect(entry.rawText, contains('input'));
    }, _RealHttp()),
  );

  test(
    'real source detail and recommendations produce two operations, not four network/source cards',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final gate = Completer<void>();
      var requests = 0;
      var recommendationAttempts = 0;
      server.listen((request) async {
        if (++requests == 2) gate.complete();
        await gate.future;
        if (request.uri.path.endsWith('/recommendation') &&
            ++recommendationAttempts == 1) {
          request.response.statusCode = 503;
        }
        request.response.write('response for ${request.uri.path}');
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      final database = AppDatabase.withExecutor(NativeDatabase.memory());
      addTearDown(database.close);
      final directory = await Directory.systemTemp.createTemp(
        'oho-source-policy-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final log = AppLog(debugBuild: false, console: false);
      addTearDown(log.close);
      await log.start(directory: directory);
      final source = await SourceInstance.create(
        const SourceManifest({
          'id': 'fixture',
          'name': 'Fixture',
          'version': '0.1.0',
          'apiVersion': 1,
        }),
        '''
          const base = 'http://127.0.0.1:${server.port}';
          defineSource({
            readingMode: 'gallery',
            display: {fields: {}, list: {}, detail: [], capabilities: {getComic: [], getRecommendations: []}},
            async getComic({comicId}, context) {
              await oho.crypto.encode(comicId);
              await oho.http.request({url: base + '/comics/' + comicId}, context);
              return {id: comicId, title: 'Actual comic title', fields: {}};
            },
            async getRecommendations({comicId}, context) {
              await oho.crypto.encode(comicId);
              const url = base + '/comics/' + comicId + '/recommendation';
              const first = await oho.http.request({url}, context);
              if (first.status === 503) await oho.http.request({url}, context);
              return {items: []};
            },
            getGallery() {return {title: 'Gallery', pages: [{id: '1'}]};},
            resolveImage() {return {url: base + '/image'};}
          });
        ''',
        store: SourcesStore(database),
        secrets: _Secrets(),
        cookies: CookieJar(),
        runtimeFactory: JsfSourceRuntime.start,
        log: log,
      );
      addTearDown(source.close);
      await Future.wait([
        source.call('getComic', {'comicId': 'original-comic-id'}),
        source.call('getRecommendations', {'comicId': 'original-comic-id'}),
      ]).timeout(const Duration(seconds: 10));
      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries, hasLength(2));
      for (final entry in entries) {
        expect(
          entry.evidence,
          hasLength(
            entry.event == 'call_completed' &&
                    entry.evidence.any(
                      (e) => e.fields['method'] == 'getRecommendations',
                    )
                ? 6
                : 4,
          ),
        );
        expect(entry.level, LogLevel.info);
        expect(entry.summary, contains('original-comic-id'));
        expect(entry.rawText, contains('0.1.0'));
      }
      final details = entries.firstWhere(
        (e) => e.heading == 'Load comic details completed',
      );
      final recommendations = entries.firstWhere(
        (e) => e.heading == 'Load recommendations completed',
      );
      expect(details.summary, contains('Actual comic title'));
      expect(details.rawText, isNot(contains('/recommendation')));
      expect(recommendations.rawText, contains('/recommendation'));
      await log.flush();
      final persisted = [
        await for (final file in directory.list())
          if (file is File && file.path.endsWith('.jsonl'))
            for (final line in const LineSplitter().convert(
              await file.readAsString(),
            ))
              jsonDecode(line) as Map,
      ];
      expect(recommendationAttempts, 2);
      expect(persisted.where((e) => e['scope'] == 'http'), isEmpty);
      expect(persisted.where((e) => e['level'] == 'warning'), isEmpty);
      expect(
        persisted.where((e) => e['event'] == 'call_completed'),
        hasLength(2),
      );
    }, _RealHttp()),
  );

  test('rejected requests retain input types, body and causal identity without credentials', () async {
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
      host.call('http.request', {
        'url': 'https://example.org/comic?q=exact-input',
        'method': 123,
        'headers': {'Authorization': 'actual-token'},
        'body': {'input': 'original-body'},
      }),
      throwsA(
        isA<SourceException>().having(
          (e) => e.diagnosticOperation,
          'operation',
          isNotNull,
        ),
      ),
    );
    final entry = (await DiagnosticsRepository(log).read()).entries.single;
    expect(entry.event, 'request_rejected');
    expect(entry.rawText, contains('exact-input'));
    expect(entry.rawText, contains('original-body'));
    expect(entry.rawText, contains('inputStructure'));
    expect(entry.rawText, contains('number'));
    expect(entry.rawText, isNot(contains('actual-token')));
  });

  test(
    'large Unicode text retains complete UTF-8 ends and exact byte ranges',
    () {
      final value = LogValue.capture('start${'字' * (1024 * 1024)}end') as Map;
      expect(value['truncated'], true);
      expect(value['originalBytes'], 5 + 3 * 1024 * 1024 + 3);
      expect(value['head'], startsWith('start'));
      expect(value['tail'], endsWith('end'));
      expect('${value['head']}${value['tail']}', isNot(contains('\uFFFD')));
      expect(
        utf8.encode('${value['head']}${value['tail']}').length,
        lessThanOrEqualTo(LogValue.maxTextBytes),
      );
    },
  );

  test('successful outer operation retains failed attempts without claiming final failure', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    await log.run(
      'comic',
      'load_details',
      () async {
        log.record(
          LogLevel.warning,
          'http',
          'request_finished',
          fields: {'status': 503, 'attempt': 1},
        );
        log.record(
          LogLevel.info,
          'http',
          'request_finished',
          fields: {'status': 200, 'attempt': 2},
        );
      },
      fields: {'comicId': 'real-id', 'comicTitle': 'A very long title ' * 100},
    );
    final entry = (await DiagnosticsRepository(log).read()).entries.single;
    expect(entry.level, LogLevel.info);
    expect(entry.summary, contains('real-id'));
    expect(entry.heading, isNot(contains('A very long')));
    expect(entry.rawText, contains('503'));
  });

  test('disk writes and queue eviction do not silently consume a different queued record', () async {
    final directory = await Directory.systemTemp.createTemp(
      'oho-log-overflow-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final log = AppLog(console: false);
    addTearDown(log.close);
    await log.start(directory: directory);
    for (var i = 0; i < 256; i++) {
      log.record(LogLevel.info, 'fixture', 'item', fields: {'index': i});
    }
    final produced = Completer<void>();
    Timer.run(() {
      for (var i = 256; i < 288; i++) {
        log.record(LogLevel.warning, 'fixture', 'item', fields: {'index': i});
      }
      produced.complete();
    });
    await produced.future;
    await log.flush();
    await log.flush();
    await log.close();
    final restarted = AppLog(console: false);
    addTearDown(restarted.close);
    await restarted.start(directory: directory);
    final records = (await restarted.snapshot()).lines
        .map((line) => jsonDecode(line) as Map)
        .toList();
    final persisted = records.where((r) => r['scope'] == 'fixture').length;
    final dropped = records
        .where((r) => r['event'] == 'records_dropped')
        .fold<int>(
          0,
          (total, record) =>
              total + (record['fields'] as Map)['dropped'] as int,
        );
    expect(persisted + dropped, 288);
    expect(AppLog.maxFileBytes * AppLog.maxFiles, 200 * 1024 * 1024);
    await restarted.close();
  });

  test('unfinished operation keeps an explicitly unknown result', () async {
    final log = AppLog(console: false);
    addTearDown(log.close);
    log.record(
      LogLevel.info,
      'source',
      'call_started',
      operation: log.newOperation(),
      fields: {'method': 'getComic', 'comicId': 'real-id'},
    );
    final repository = DiagnosticsRepository(log);
    expect(
      (await repository.read()).entries.single.heading,
      contains('In progress'),
    );
    await log.close();
    final entry = (await repository.read()).entries.firstWhere(
      (e) => e.scope == 'source',
    );
    expect(entry.heading, contains('Result unknown'));
    expect(entry.summary, contains('real-id'));
  });
}
