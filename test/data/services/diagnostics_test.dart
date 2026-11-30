import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/data/repositories/diagnostics_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppLog logger({bool verbose = false}) {
    final log = AppLog(console: false, verbose: verbose);
    addTearDown(log.close);
    return log;
  }

  test('levels and session-only verbose mode gate debug logs', () async {
    final log = logger();
    expect(log.verbose, isFalse);

    log.debug('http', 'GET https://example.org -> 200');
    log.info('app', 'App started');
    log.warning('http', 'GET https://example.org -> 503');
    log.error('source', 'getComic failed', error: StateError('boom'));

    var entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries.map((e) => e.level).toList(), [
      LogLevel.error,
      LogLevel.warning,
      LogLevel.info,
    ]);

    log.verbose = true;
    log.debug('http', 'GET https://example.org/2 -> 200');
    entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries.first.level, LogLevel.debug);
    expect(entries.first.message, 'GET https://example.org/2 -> 200');

    // New session defaults back to verbose=false.
    final nextSession = logger();
    expect(nextSession.verbose, isFalse);
  });

  test('cancellation is suppressed by default and downgraded to debug in verbose mode', () async {
    final quietLog = logger();
    quietLog.error(
      'source',
      'Cancelled',
      error: const SourceException('cancelled', 'Closed'),
      stack: StackTrace.current,
    );
    expect((await DiagnosticsRepository(quietLog).read()).entries, isEmpty);

    final verboseLog = logger(verbose: true);
    verboseLog.error(
      'source',
      'Cancelled',
      error: const SourceException('runtimeClosed', 'Exited'),
      stack: StackTrace.current,
    );
    final entries = (await DiagnosticsRepository(verboseLog).read()).entries;
    expect(entries, hasLength(1));
    expect(entries.single.level, LogLevel.debug);
    expect(entries.single.stack, isNull);
  });

  test('warning does not suppress downstream error, error deduplicates same instance', () async {
    final log = logger();
    final shared = SourceException('timeout', 'Timed out');

    log.warning('http', 'GET /1 timed out', error: shared);
    log.error('source', 'getComic failed', error: shared);
    // Upper UI/observer receiving the exact same exception instance skips.
    log.error('comic', 'Load comic failed', error: shared);
    // A separate retry throwing a distinct exception instance is recorded.
    log.error(
      'source',
      'getComic retry failed',
      error: SourceException('timeout', 'Timed out'),
    );

    final entries = (await DiagnosticsRepository(log).read()).entries;
    expect(entries, hasLength(3));
    expect(entries.where((e) => e.level == LogLevel.warning), hasLength(1));
    expect(entries.where((e) => e.level == LogLevel.error), hasLength(2));
  });

  test(
    'oversized records are bounded under 64 KiB without dropping the error',
    () async {
      final log = logger();
      log.error(
        'source',
        'Huge payload failure',
        fields: {'huge': List.generate(32, (i) => 'item-$i-${'x' * 3000}')},
        error: StateError('bad state'),
        stack: StackTrace.fromString('frame\n' * 5000),
      );
      final lines = (await log.snapshot()).lines;
      expect(lines, hasLength(1));
      expect(
        utf8.encode(lines.single).length,
        lessThanOrEqualTo(AppLog.maxRecordBytes),
      );
      final entry = decodeDiagnostics(lines).single;
      expect(entry.message, 'Huge payload failure');
      expect(entry.error, contains('bad state'));
    },
  );

  test('legacy v3 files are cleaned on start and retention/rolling limits are enforced', () async {
    final directory = await Directory.systemTemp.createTemp('oho-diag-');
    addTearDown(() => directory.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final legacy = File(
      '${directory.path}${Platform.pathSeparator}oho-1000-abcdef01-1.jsonl',
    );
    await legacy.writeAsString('{"legacy":true}\n');
    final legacyMarker = File(
      '${directory.path}${Platform.pathSeparator}.selected-evidence-v3',
    );
    await legacyMarker.writeAsString('3');

    // Create 6 v4 files and one expired v4 file to test pruning.
    final now = DateTime.now();
    final expired = File(
      '${directory.path}${Platform.pathSeparator}oho-v4-${now.subtract(const Duration(days: 8)).millisecondsSinceEpoch}-aaaaaaaa-1.jsonl',
    );
    await expired.writeAsString(
      '${jsonEncode({'id': 'old-1', 'time': now.subtract(const Duration(days: 8)).toUtc().toIso8601String(), 'level': 'info', 'tag': 'app', 'message': 'Expired'})}\n',
    );
    for (var i = 0; i < 6; i++) {
      final f = File(
        '${directory.path}${Platform.pathSeparator}oho-v4-${now.subtract(Duration(minutes: 10 - i)).millisecondsSinceEpoch}-bbbbbbbb-$i.jsonl',
      );
      await f.writeAsString(
        '${jsonEncode({'id': 'keep-$i', 'time': now.toUtc().toIso8601String(), 'level': 'info', 'tag': 'app', 'message': 'msg-$i'})}\n',
      );
    }

    final log = logger();
    await log.start(directory: directory);

    expect(await legacy.exists(), isFalse);
    expect(await legacyMarker.exists(), isFalse);
    expect(await expired.exists(), isFalse);
    final v4Files = await directory
        .list()
        .where((e) => e is File && e.path.endsWith('.jsonl'))
        .toList();
    expect(v4Files.length, lessThanOrEqualTo(AppLog.maxFiles));
    // Migration must not emit noisy warnings.
    expect(
      (await DiagnosticsRepository(
        log,
      ).read()).entries.where((e) => e.isProblem),
      isEmpty,
    );
  });

  test('decodeDiagnostics skips malformed lines and orders same-timestamp records newest first', () {
    final time = DateTime.now().toUtc().toIso8601String();
    final lines = [
      'not-json',
      '',
      for (final i in [9, 10, 2])
        jsonEncode({
          'id': 'session-$i',
          'time': time,
          'level': 'info',
          'tag': 'app',
          'message': 'Event $i',
        }),
    ];
    final entries = decodeDiagnostics(lines);
    expect(entries.map((e) => e.id), ['session-10', 'session-9', 'session-2']);
  });

  test('clear cannot be undone by an in-flight read and export uses plain text only', () async {
    final directory = await Directory.systemTemp.createTemp('oho-export-');
    addTearDown(() => directory.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final log = logger();
    await log.start(directory: directory);
    final repository = DiagnosticsRepository(log);

    log.info('app', 'First message');
    final reading = repository.read();
    await repository.clear();
    await reading;
    expect((await repository.read()).entries, isEmpty);

    log.error(
      'source',
      'getComic failed',
      sourceId: 'jm',
      fields: {'comicId': '12345'},
      error: const SourceException('httpError', '503'),
    );
    final exported = await repository.export();
    final content = await exported.readAsString();
    expect(content, contains('Oho Logs'));
    expect(content, contains('[ERROR] [source:jm] getComic failed'));
    expect(content, contains('comicId: 12345'));
    expect(content, isNot(contains('Raw events (JSONL)')));
    expect(content, isNot(contains('"schema"')));
  });
}
