import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/runtime/jsf.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/app/diagnostics_observer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/logging/redaction.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/settings/diagnostics_view_model.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppLog logger({bool debug = false}) {
    final log = AppLog(debugBuild: debug, console: false);
    addTearDown(log.close);
    return log;
  }

  test(
    'HTTP timeout survives the real host and JavaScript boundary',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(
        (_) {},
      ); // Keep the response pending until the request times out.
      addTearDown(() => server.close(force: true));
      final log = logger();
      final host = SourceHost(
        log: log,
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
        async getComic({url}) { return await oho.http.request({url, timeoutMs: 50}); }
      });
    ''', host.call);
      addTearDown(runtime.close);
      try {
        await runtime.invoke('getComic', {
          'url': 'http://127.0.0.1:${server.port}/chapter?query=private',
        });
        fail('Expected timeout');
      } on SourceException catch (error, stack) {
        expect(error.code, 'timeout');
        expect(error.diagnosticOperation, isNotNull);
        log.record(
          LogLevel.warning,
          'source',
          'call_failed',
          operation: log.newOperation(),
          error: error,
          fields: {'method': 'getComic'},
        );
        log.failure('comic', 'Load comic details failed', error, stack);
      }
      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries, hasLength(1));
      expect(entries.single.evidence, hasLength(4));
      expect(entries.single.text, contains('TimeoutException'));
      expect(entries.single.text, isNot(contains('query=private')));
    }, _RealHttpOverrides()),
  );

  test(
    'clear cannot be undone by an in-flight decode or cached history',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'oho-clear-test-',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });
      final log = logger();
      final repository = DiagnosticsRepository(log);
      log.record(LogLevel.info, 'app', 'initialized');
      final reading = repository.read();
      await repository.clear();
      await reading;
      expect((await repository.read()).entries, isEmpty);
    },
  );

  test(
    'one timeout retains transport, source and UI evidence in one failure',
    () async {
      final log = logger();
      final request = log.newOperation();
      final source = log.newOperation();
      log.record(
        LogLevel.warning,
        'http',
        'request_finished',
        operation: request,
        error: TimeoutException('HTTP request timed out'),
        fields: {
          'method': 'GET',
          'url': 'https://example.org/chapter?token=secret',
          'durationMs': 25,
          'state': 'timeout',
        },
      );
      final failure = SourceException(
        'timeout',
        'HTTP request timed out',
        diagnosticOperation: request,
      );
      log.record(
        LogLevel.warning,
        'source',
        'call_failed',
        operation: source,
        sourceId: 'fixture',
        sourceName: 'Fixture',
        error: failure,
        fields: {'method': 'getChapter'},
      );
      log.failure(
        'reader',
        'Load reading chapter failed',
        failure,
        StackTrace.current,
      );

      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries, hasLength(1));
      final entry = entries.single;
      expect(entry.heading, 'Load reading chapter failed');
      expect(entry.evidence, hasLength(3));
      expect(entry.sourceName, 'Fixture');
      expect(entry.text, contains('TimeoutException'));
      expect(entry.text, contains('SourceException'));
      expect(entry.text, contains('causeOperation: $request'));
      expect(entry.text, isNot(contains('token=secret')));
    },
  );

  test(
    'independent identical failures and retries are not deduplicated',
    () async {
      final log = logger();
      for (var i = 0; i < 3; i++) {
        log.failure(
          'reader',
          'Load chapter failed',
          SourceException(
            'timeout',
            'Timed out',
            diagnosticOperation: log.newOperation(),
          ),
          StackTrace.current,
        );
      }
      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries, hasLength(3));
      expect(entries.map((e) => e.id).toSet(), hasLength(3));
    },
  );

  test('same timestamps use numeric sequence, newest first', () {
    final time = DateTime.now().toUtc().toIso8601String();
    final lines = [
      for (final i in [9, 10, 2])
        jsonEncode({
          'id': 'session-$i',
          'session': 'session',
          'time': time,
          'level': 'info',
          'scope': 'app',
          'event': 'initialized',
        }),
    ];
    final entries = decodeDiagnostics((lines: lines, debug: false));
    expect(entries.map((e) => e.id), ['session-10', 'session-9', 'session-2']);
  });

  test('operation IDs from different sessions never merge', () {
    final lines = [
      for (final session in ['a', 'b'])
        jsonEncode({
          'id': '$session-1',
          'session': session,
          'time': DateTime.now().toUtc().toIso8601String(),
          'level': 'error',
          'scope': 'source',
          'event': 'call_failed',
          'operation': 'op-1',
          'parent': 'op-2',
        }),
    ];
    expect(decodeDiagnostics((lines: lines, debug: false)), hasLength(2));
  });

  test(
    'successful requests are contextual and failures remain discoverable',
    () async {
      final log = logger();
      log.record(
        LogLevel.info,
        'http',
        'request_finished',
        fields: {
          'method': 'GET',
          'url': 'https://example.org/ok',
          'status': 200,
        },
      );
      log.record(
        LogLevel.warning,
        'http',
        'request_finished',
        fields: {
          'method': 'GET',
          'url': 'https://example.org/bad',
          'status': 503,
        },
      );
      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries.where(LogFilter().matches), hasLength(1));
      expect(
        entries.where(LogFilter(includeContext: true).matches),
        hasLength(2),
      );
      expect(
        entries.where(LogFilter(problemsOnly: true).matches).single.heading,
        contains('failed'),
      );
      expect(entries.where(LogFilter(query: '503').matches), hasLength(1));
    },
  );

  test('cancellation is not recorded as a user-visible failure', () async {
    final log = logger();
    log.failure(
      'reader',
      'Open reader failed',
      const SourceException('cancelled', 'Closed'),
      StackTrace.current,
    );
    expect((await DiagnosticsRepository(log).read()).entries, isEmpty);
  });

  test('redaction removes all query values, credentials and token paths', () {
    final url = LogRedaction.url(
      'https://user:pass@example.org/token/pathsecret/chapter?q=private&api_key=secret#fragment',
    );
    expect(url, contains('example.org'));
    for (final secret in [
      'user',
      'pass',
      'pathsecret',
      'private',
      '=secret',
      'fragment',
    ]) {
      expect(url, isNot(contains(secret)));
    }
    expect(
      LogRedaction.text(
        'Authorization: Bearer credential\nCookie: session=abc',
      ),
      isNot(contains('credential')),
    );
  });

  test(
    'legacy records are redacted again and malformed records are isolated',
    () {
      final entries = decodeDiagnostics((
        debug: false,
        lines: [
          '{interrupted',
          jsonEncode({
            'id': 'old-1',
            'session': 'old',
            'time': DateTime.now().toUtc().toIso8601String(),
            'level': 'warning',
            'scope': 'http',
            'event': 'request_finished',
            'fields': {
              'url': 'https://example.org/path?q=privateSearch',
              'status': 500,
            },
          }),
        ],
      ));
      expect(entries, hasLength(1));
      expect(entries.single.text, isNot(contains('privateSearch')));
      expect(entries.single.text, contains('/path'));
    },
  );

  test(
    'multi-byte oversized evidence is truncated, not silently discarded',
    () async {
      final log = logger();
      log.record(
        LogLevel.error,
        'source',
        'call_failed',
        message: '字' * 12000,
        error: Exception('字' * 12000),
        stack: StackTrace.fromString('字' * 15000),
        fields: {'url': 'https://example.org/${'字' * 12000}'},
      );
      final snapshot = await log.snapshot();
      expect(snapshot.lines, hasLength(1));
      expect(
        utf8.encode(snapshot.lines.single).length,
        lessThanOrEqualTo(64 * 1024),
      );
      expect(snapshot.lines.single, contains('truncated'));
    },
  );

  test('disk history survives restart and memory snapshot does not duplicate writes', () async {
    final directory = await Directory.systemTemp.createTemp('oho-log-test-');
    addTearDown(() => directory.delete(recursive: true));
    final first = logger();
    await first.start(directory: directory);
    first.record(LogLevel.info, 'app', 'initialized');
    await first.flush();
    expect((await DiagnosticsRepository(first).read()).entries, hasLength(1));
    await first.close();
    final second = logger();
    await second.start(directory: directory);
    final entries = (await DiagnosticsRepository(second).read()).entries;
    expect(entries.any((e) => e.heading == 'Application ready'), isTrue);
    await second.close();
  });

  test('retention removes expired files and bounds file count', () async {
    final directory = await Directory.systemTemp.createTemp(
      'oho-retention-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final old = File(
      '${directory.path}/oho-${DateTime.now().subtract(const Duration(days: 8)).millisecondsSinceEpoch}-abcd-1.jsonl',
    );
    await old.writeAsString('expired');
    final log = logger();
    await log.start(directory: directory);
    expect(await old.exists(), isFalse);
    for (var i = 0; i < 6; i++) {
      await File(
        '${directory.path}/oho-${DateTime.now().millisecondsSinceEpoch + i}-aaaa-$i.jsonl',
      ).writeAsString('fixture');
    }
    await log.flush();
    final files = await directory
        .list()
        .where((e) => e.path.endsWith('.jsonl'))
        .toList();
    expect(files.length, lessThanOrEqualTo(AppLog.maxFiles));
    expect(
      (await DiagnosticsRepository(
        log,
      ).read()).entries.any((e) => e.heading.contains('storage limit')),
      isTrue,
    );
    await log.close();
  });

  test(
    'view model refreshes live, pauses for browsing and removes its listener',
    () async {
      final log = logger();
      final model = DiagnosticsViewModel(DiagnosticsRepository(log));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      log.failure(
        'comic',
        'Load details failed',
        StateError('fixture'),
        StackTrace.current,
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(model.visible.single.heading, 'Load details failed');
      model.holdUpdates = true;
      log.record(LogLevel.info, 'app', 'initialized');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(model.hasNewRecords, isTrue);
      expect(model.entries, hasLength(1));
      await model.showNewRecords();
      expect(model.entries, hasLength(2));
      model.setFilter(problemsOnly: true);
      expect(model.visible, hasLength(1));
      model.dispose();
      log.record(LogLevel.info, 'app', 'starting');
      await Future<void>.delayed(const Duration(milliseconds: 400));
    },
  );

  test(
    'exports preserve complete context, filters, privacy and clear epoch',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'oho-export-test-',
      );
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });
      final log = logger();
      final repository = DiagnosticsRepository(log);
      log.record(LogLevel.info, 'app', 'initialized');
      log.failure(
        'reader',
        'Read chapter failed',
        StateError('https://example.org/comic?q=private'),
        StackTrace.current,
      );
      final file = await repository.export(
        filter: LogFilter(problemsOnly: true),
      );
      final text = await file.readAsString();
      expect(text, contains('Operations: 1'));
      expect(text, contains('Read chapter failed'));
      expect(text, contains('Evidence (1 events'));
      expect(text, contains('Privacy:'));
      expect(text, isNot(contains('q=private')));
      final snapshot = await log.snapshot();
      await repository.clear();
      expect((await repository.read()).entries, isEmpty);
      expect(await file.exists(), isFalse);
      await expectLater(
        log.saveExport('stale', epoch: snapshot.epoch),
        throwsStateError,
      );
    },
  );

  test(
    'handled pagination errors retain the original exception and stack',
    () async {
      final log = logger();
      final failure = StateError('Invalid page response');
      final model = ComicPaginationViewModel(
        (_) async => throw failure,
        onError: (error, stack) =>
            log.failure('search', 'Load search page failed', error, stack),
      );
      addTearDown(model.dispose);
      await model.load();
      expect(model.state.error, contains('Invalid page response'));
      final entry = (await DiagnosticsRepository(log).read()).entries.single;
      expect(entry.heading, 'Load search page failed');
      expect(entry.text, contains('stack:'));
    },
  );

  test(
    'asynchronous provider failures are recorded without provider arguments',
    () async {
      final log = logger();
      final provider = FutureProvider<int>(
        (ref) => throw StateError('provider failed'),
      );
      final container = ProviderContainer(
        observers: [DiagnosticsObserver(log)],
      );
      addTearDown(container.dispose);
      await expectLater(container.read(provider.future), throwsStateError);
      final entries = (await DiagnosticsRepository(log).read()).entries;
      expect(entries.single.text, contains('provider failed'));
    },
  );
}
