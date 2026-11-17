import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/stores/history_store.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/preferences/reader_preferences.dart';
import 'package:oho/ui/reader/chapter_image_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences implements SharedPreferencesAsync {
  _Preferences({this.fail = false});
  final values = <String, String>{};
  final bool fail;
  @override
  Future<String?> getString(String key) async {
    if (fail) throw StateError('Preferences unavailable');
    return values[key];
  }

  @override
  Future<Map<String, Object?>> getAll({Set<String>? allowList}) async {
    if (fail) throw StateError('Preferences unavailable');
    return Map<String, Object?>.from(values);
  }

  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History implements HistoryStore {
  bool fail = false;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #save) {
      return fail
          ? Future<void>.error(StateError('History unavailable'))
          : Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

class _Pages implements ChapterContent {
  bool fail = false;
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 3;
  @override
  Future<Uint8List> readPage(int index) async {
    if (fail) throw StateError('Image unavailable');
    return Uint8List.fromList([index]);
  }
}

Future<ui.Image> _decode(Uint8List _) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(1, 1);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppLog log;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho-log-policy-');
    log = AppLog(debugBuild: false, console: false);
    await log.start(directory: directory);
  });

  tearDown(() async {
    await log.close();
    await directory.delete(recursive: true);
  });

  Future<List<Map<String, dynamic>>> disk() async {
    await log.flush();
    return [
      await for (final file in directory.list())
        if (file is File && file.path.endsWith('.jsonl'))
          for (final line in const LineSplitter().convert(
            await file.readAsString(),
          ))
            jsonDecode(line) as Map<String, dynamic>,
    ];
  }

  Future<List<LogEntry>> entries() async => decodeDiagnostics((
    lines: (await log.snapshot()).lines,
    debug: false,
  ), currentSession: log.sessionId);

  test(
    'reading page successes are quiet while page failures remain actionable',
    () async {
      final pages = _Pages();
      final cache = ChapterImageCache(pages, log: log, decode: _decode);
      addTearDown(cache.dispose);
      await cache.prepare();
      expect(cache.completed, 3);
      expect(await disk(), isEmpty);
      expect((await entries()).where(LogFilter().matches), isEmpty);
      pages.fail = true;
      final failed = ChapterImageCache(pages, log: log, decode: _decode);
      addTearDown(failed.dispose);
      await failed.load(1);
      expect(failed[1].error, isStateError);
      final visible = (await entries()).where(LogFilter().matches).single;
      expect(visible.event, 'page_load_failed');
      expect(visible.rawText, contains('"page":2'));
    },
  );

  test(
    'preference reads and writes do not create durable success operations',
    () async {
      final backend = _Preferences();
      final store = PreferencesStore.logged(log, backend);
      await store.setString('theme', 'dark');
      expect(await store.getString('theme'), 'dark');
      expect(await disk(), isEmpty);
      expect((await entries()).where(LogFilter().matches), isEmpty);
      final failed = PreferencesStore.logged(log, _Preferences(fail: true));
      await expectLater(failed.getString('theme'), throwsStateError);
      expect(
        (await entries()).where(LogFilter().matches).single.event,
        'load_failed',
      );
      expect((await disk()).single['event'], 'load_failed');
    },
  );

  test(
    'preference fallback is one warning rather than a lower-level error',
    () async {
      final preferences = await ReaderPreferences.load(
        store: PreferencesStore.logged(log, _Preferences(fail: true)),
        log: log,
      );
      addTearDown(preferences.dispose);
      expect(preferences.errorMessage, isNotNull);
      final visible = (await entries()).where(LogFilter().matches).toList();
      expect(visible, hasLength(1));
      expect(visible.single.level, LogLevel.warning);
      expect((await disk()).where((e) => e['level'] == 'error'), isEmpty);
    },
  );

  test('progress saves are quiet but failure and recovery persist', () async {
    final store = _History();
    final history = HistoryRepository(store, log: log);
    Future<void> save() => history.save(
      comic: const ComicIdentity('site', 'comic'),
      summary: const ComicSummary(
        sourceId: 'site',
        id: 'comic',
        title: 'Comic',
      ),
      chapterId: 'chapter',
      chapterNumber: 1,
      hasMultipleChapters: false,
      title: 'Chapter',
      pageCount: 3,
      position: const ReadingPosition(pageIndex: 1, pageOffset: 0),
    );
    await save();
    expect(await disk(), isEmpty);
    store.fail = true;
    await expectLater(save(), throwsStateError);
    store.fail = false;
    await save();
    expect((await disk()).map((e) => e['event']), [
      'progress_save_started',
      'progress_save_failed',
      'progress_save_recovered',
    ]);
    expect((await entries()).where(LogFilter().matches), hasLength(2));
  });

  test(
    'routine successes remain bounded context in release, not disk history',
    () async {
      for (var i = 0; i < 90; i++) {
        await log.run('comic', 'load_cover', () async {
          log.record(LogLevel.info, 'comic_cache', 'cover_hit');
        }, policy: LogPolicy.diagnostic);
      }
      expect(await disk(), isEmpty);
      final history = await entries();
      expect(history.where(LogFilter().matches), isEmpty);
      expect(history, isNotEmpty);
      expect(history.every((entry) => entry.level == LogLevel.trace), isTrue);
      expect(
        history.where(LogFilter(levels: {LogLevel.trace}).matches),
        hasLength(history.length),
      );
      expect(history.where(LogFilter(scopes: {'comic'}).matches), isEmpty);
      expect(history.where(LogFilter(query: 'cover').matches), isEmpty);
      final raw = (await log.snapshot()).lines.map(
        (line) => jsonDecode(line) as Map,
      );
      expect(raw.every((record) => record['level'] == 'trace'), isTrue);
      expect(raw.any((record) => record.containsKey('contextOnly')), isFalse);
      expect(history.expand((e) => e.evidence).length, lessThanOrEqualTo(128));
    },
  );

  test(
    'business starts and outcomes persist without successful nested work',
    () async {
      await log.run('comic', 'load_details', () async {
        await log.run(
          'source',
          'read_image',
          () async {},
          policy: LogPolicy.diagnostic,
        );
      });
      expect((await disk()).map((e) => e['event']), [
        'load_details_started',
        'load_details_completed',
      ]);
      final visible = (await entries()).where(LogFilter().matches).toList();
      expect(visible, hasLength(1));
      expect(visible.single.event, 'load_details_completed');
    },
  );

  test(
    'failure promotes only causally related sanitized release context',
    () async {
      log.secret('credential-value');
      await log.run(
        'comic',
        'load_cover',
        () async {},
        policy: LogPolicy.diagnostic,
      );
      final error = StateError('final failure');
      await expectLater(
        log.run('comic', 'load_details', () async {
          await log.run('source', 'read_image', () async {
            log.record(
              LogLevel.info,
              'http',
              'request_started',
              policy: LogPolicy.diagnostic,
              fields: {'url': 'https://example.org/credential-value'},
            );
          }, policy: LogPolicy.diagnostic);
          throw error;
        }),
        throwsA(same(error)),
      );
      final records = await disk();
      expect(records.any((e) => e['event'] == 'load_cover_completed'), isFalse);
      expect(records.any((e) => e['event'] == 'read_image_completed'), isTrue);
      expect(records.any((e) => e['event'] == 'request_started'), isTrue);
      expect(jsonEncode(records), isNot(contains('credential-value')));
      expect(jsonEncode(records), contains('REDACTED'));
      final visible = (await entries()).where(LogFilter().matches).toList();
      expect(visible, hasLength(1));
      expect(visible.single.level, LogLevel.error);
    },
  );

  test(
    'retry failures are not default-visible or durable before a final result',
    () async {
      final task = log.newOperation();
      await log.inOperation(task, () async {
        await expectLater(
          log.run('download', 'page_read', () async {
            log.record(
              LogLevel.warning,
              'http',
              'request_finished',
              fields: {'status': 503},
            );
            throw const SourceException('busy', 'Retry later');
          }, policy: LogPolicy.attempt),
          throwsA(isA<SourceException>()),
        );
      });
      expect(await disk(), isEmpty);
      expect((await entries()).where(LogFilter().matches), isEmpty);
      log.record(LogLevel.info, 'download', 'completed', operation: task);
      final visible = (await entries()).where(LogFilter().matches).toList();
      expect(visible.single.event, 'completed');
      expect(visible.single.level, LogLevel.info);
      expect((await disk()).map((e) => e['event']), ['completed']);
    },
  );

  test('final download failure promotes prior attempts only once', () async {
    final task = log.newOperation();
    final error = const SourceException('busy', 'Still busy');
    await log.inOperation(task, () async {
      for (var attempt = 1; attempt <= 2; attempt++) {
        await expectLater(
          log.run(
            'download',
            'page_read',
            () async {
              throw error;
            },
            policy: LogPolicy.attempt,
            fields: {'attempt': attempt},
          ),
          throwsA(same(error)),
        );
      }
      log.record(LogLevel.error, 'download', 'failed', error: error);
      log.failure('downloads', 'Download failed', error, StackTrace.current);
    });
    final records = await disk();
    expect(
      records.where((e) => e['event'] == 'page_read_failed'),
      hasLength(2),
    );
    expect(records.map((e) => e['id']).toSet(), hasLength(records.length));
    expect((await entries()).where(LogFilter().matches), hasLength(1));
  });

  test(
    'routine failures stay visible and survive restart with their context',
    () async {
      await expectLater(
        log.run('reading', 'page_load', () async {
          log.record(LogLevel.info, 'http', 'request_started');
          throw StateError('Image decoding failed');
        }, policy: LogPolicy.diagnostic),
        throwsStateError,
      );
      await log.close();
      log = AppLog(debugBuild: false, console: false);
      await log.start(directory: directory);
      final visible = (await entries())
          .where(LogFilter().matches)
          .where((e) => e.scope == 'reading')
          .toList();
      expect(visible, hasLength(1));
      expect(visible.single.event, 'page_load_failed');
      expect(visible.single.rawText, contains('request_started'));
    },
  );

  test('normal cancellation and superseded results stay contextual', () async {
    await expectLater(
      log.run('comic', 'load_details', () async {
        throw const SourceException('cancelled', 'Page left');
      }),
      throwsA(isA<SourceException>()),
    );
    await log.run(
      'reading',
      'page_load',
      () async {},
      policy: LogPolicy.diagnostic,
      resultFields: (_) => {'state': 'superseded'},
    );
    final visible = (await entries()).where(LogFilter().matches).toList();
    expect(visible, isEmpty);
    expect((await disk()).map((e) => e['event']), [
      'load_details_started',
      'load_details_cancelled',
    ]);
    await log.close();
    log = AppLog(debugBuild: false, console: false);
    await log.start(directory: directory);
    expect(
      (await entries())
          .where(LogFilter().matches)
          .where((e) => e.scope != 'app'),
      isEmpty,
    );
  });

  test(
    'unfinished routine work is hidden but business work remains in progress',
    () async {
      log.record(
        LogLevel.info,
        'reading',
        'page_load_started',
        operation: log.newOperation(),
        policy: LogPolicy.diagnostic,
      );
      log.record(
        LogLevel.info,
        'comic',
        'load_details_started',
        operation: log.newOperation(),
      );
      final visible = (await entries()).where(LogFilter().matches).toList();
      expect(visible, hasLength(1));
      expect(visible.single.heading, contains('In progress'));
    },
  );

  test(
    'partial outcomes and preference/progress failures remain visible',
    () async {
      await log.run(
        'comic_export',
        'export',
        () async {},
        resultFields: (_) => {'state': 'partial'},
      );
      log.record(
        LogLevel.error,
        'preferences',
        'load_failed',
        error: StateError('Read failed'),
      );
      log.record(
        LogLevel.error,
        'reading',
        'progress_save_failed',
        error: StateError('Write failed'),
      );
      log.record(LogLevel.info, 'reading', 'progress_save_recovered');
      final visible = (await entries()).where(LogFilter().matches).toList();
      expect(visible, hasLength(4));
      expect(visible.where((e) => e.level == LogLevel.warning), hasLength(1));
    },
  );

  test('evicted evidence is marked incomplete on durable failures', () async {
    log.inOperation(log.newOperation(), () {
      for (var i = 0; i < 130; i++) {
        log.record(
          LogLevel.info,
          'http',
          'request_finished',
          policy: LogPolicy.diagnostic,
        );
      }
      log.failure(
        'comic',
        'Load failed',
        StateError('Failed'),
        StackTrace.current,
      );
    });
    final record = (await disk()).singleWhere(
      (e) => e['event'] == 'operation_failed',
    );
    expect(record['fields']['contextMayBeIncomplete'], isTrue);
    final visible = (await entries()).where(LogFilter().matches).single;
    expect(visible.summary, contains('context may have expired'));
    log.failure(
      'comic',
      'Unrelated failure',
      StateError('New'),
      StackTrace.current,
    );
    final unrelated = (await disk()).singleWhere(
      (e) => e['title'] == 'Unrelated failure',
    );
    expect(unrelated['fields']['contextMayBeIncomplete'], isNull);
  });

  test('legacy successful cover and page records are hidden without deleting failures', () async {
    for (final (scope, action) in [
      ('comic', 'load_cover'),
      ('reading', 'page_load'),
      ('download', 'page_read'),
    ]) {
      await log.run(scope, action, () async {}, policy: LogPolicy.diagnostic);
    }
    await expectLater(
      log.run('comic', 'load_cover', () async {
        throw StateError('Cover failed');
      }, policy: LogPolicy.diagnostic),
      throwsStateError,
    );
    final legacy = (await log.snapshot()).lines.map((line) {
      final record = jsonDecode(line) as Map<String, dynamic>;
      record.remove('contextOnly');
      if (record['level'] == 'trace') record['level'] = 'info';
      return jsonEncode(record);
    }).toList();
    final visible = decodeDiagnostics((lines: legacy, debug: false))
        .where(LogFilter().matches)
        .toList();
    expect(visible, hasLength(1));
    expect(visible.single.event, 'load_cover_failed');
  });

  test('standalone attempts cannot silently discard final failures', () async {
    await expectLater(
      log.run('reading', 'page_load', () async {
        throw StateError('No owner');
      }, policy: LogPolicy.attempt),
      throwsStateError,
    );
    expect(
      (await disk()).where((e) => e['event'] == 'page_load_failed'),
      hasLength(1),
    );
    expect((await entries()).where(LogFilter().matches), hasLength(1));
  });

  test(
    'identical errors from independent operations remain separate',
    () async {
      for (var i = 0; i < 2; i++) {
        await expectLater(
          log.run('comic', 'load_details', () async {
            throw StateError('Same text');
          }),
          throwsStateError,
        );
      }
      expect((await entries()).where(LogFilter().matches), hasLength(2));
    },
  );

  test(
    'the same exception across operation layers retains explicit causality',
    () async {
      final error = StateError('One root cause');
      await expectLater(
        log.run('comic', 'load_details', () async {
          log.record(
            LogLevel.error,
            'source',
            'call_failed',
            operation: log.newOperation(),
            error: error,
          );
          throw error;
        }),
        throwsA(same(error)),
      );
      expect((await entries()).where(LogFilter().matches), hasLength(1));
    },
  );
}
