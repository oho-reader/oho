import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/local/comic_export_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comic_export_coordinator.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

const _comic = ComicSummary(sourceId: 'source', id: 'comic', title: 'Comic');
const _other = ComicSummary(sourceId: 'source', id: 'other', title: 'Other');

ChapterDownloadInfo _chapter(ComicSummary comic, int order) =>
    ChapterDownloadInfo(
      '${comic.id}-$order',
      comic,
      ChapterInfo(id: '$order', title: 'Chapter $order', order: order),
      1,
    );

class _Downloads implements DownloadRepository {
  final events = <String>[];
  bool failPackage = false;

  @override
  final List<ChapterDownloadInfo> chapters = [
    _chapter(_comic, 1),
    _chapter(_comic, 2),
    _chapter(_comic, 3),
    _chapter(_other, 1),
  ];

  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) =>
      chapters
          .where((chapter) => chapter.comic.identity.key == comic.key)
          .toList()
        ..sort((a, b) => a.chapter.order.compareTo(b.chapter.order));

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String id) async {
    events.add('read');
    if (failPackage && comic.id == 'comic') {
      throw StateError('private error details');
    }
    return _Page('Chapter $id', int.parse(id));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Page implements ChapterContent {
  _Page(this.title, this.marker);
  @override
  final String title;
  final int marker;
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async =>
      Uint8List.fromList([0xff, 0xd8, 0xff, marker]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporary;
  late _Downloads downloads;
  late ComicExportCoordinator repository;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('comic-transfer-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => temporary.path,
        );
    downloads = _Downloads();
    repository = ComicExportCoordinator(null, downloads);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('oho/export_files'),
          null,
        );
    await temporary.delete(recursive: true);
  });

  test('comic selection exports all downloaded chapters in order', () async {
    final items = await repository.selected({_comic.identity.key});
    expect(items, hasLength(1));
    expect(items.single.chapterIds, ['1', '2', '3']);
  });

  for (final failure in ['none', 'save', 'package']) {
    testWidgets(
      'export picks first and notifies without result dialogs ($failure)',
      (tester) async {
        late Future<void> operation;
        downloads.failPackage = failure == 'package';
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('oho/export_files'), (
              call,
            ) async {
              downloads.events.add(call.method);
              if (call.method == 'pick') return 'content://exports';
              if (call.method == 'save') {
                final arguments = Map<String, Object?>.from(
                  call.arguments as Map,
                );
                expect(
                  await File(arguments['path'] as String).exists(),
                  isTrue,
                );
                if (failure == 'save' &&
                    (arguments['path'] as String).contains('Comic')) {
                  throw PlatformException(
                    code: 'storage',
                    message: 'private error details',
                  );
                }
              }
              return null;
            });
        final log = AppLog(console: false);
        addTearDown(log.close);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              downloadRepositoryProvider.overrideWithValue(downloads),
              appLogProvider.overrideWithValue(log),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => TextButton(
                    onPressed: () {
                      operation = exportSelectedComics(context, ref, {
                        'comic-1',
                        'other-1',
                      });
                    },
                    child: const Text('Start'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(() => tester.tap(find.text('Start')));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        // Real ZIP/file I/O must run outside the widget test's fake clock.
        await tester.runAsync(() async {
          await tester.tap(find.text('导出'));
          await operation.timeout(const Duration(seconds: 10));
        });
        await tester.pumpAndSettle();
        expect(downloads.events.first, 'pick');
        final snapshot = await tester.runAsync(log.snapshot);
        expect(
          downloads.events.where((event) => event == 'save'),
          hasLength(failure == 'package' ? 1 : 2),
          reason: snapshot?.lines.join('\n'),
        );
        expect(downloads.events.last, 'release');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(
          find.text(
            failure != 'none'
                ? '已导出 1 部，失败 1 部\nComic\n详细原因请查看日志'
                : '已导出 2 部漫画',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('private error details'), findsNothing);
        if (failure != 'none') {
          expect(snapshot!.lines.join('\n'), contains('private error details'));
          expect(snapshot.lines.join('\n'), contains('Comic'));
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  test(
    'selection counts only checked chapters and groups them by comic',
    () async {
      final items = await repository.selected({
        'comic-3',
        'comic-1',
        'other-1',
      });

      expect(items.map((item) => item.title), ['Comic', 'Other']);
      expect(items.map((item) => item.chapterCount), [2, 1]);
    },
  );

  test('ZIP contains only checked chapters in reading order', () async {
    final items = await repository.selected({'comic-3', 'comic-1'});
    // A later completed download must not expand the confirmed selection.
    downloads.chapters.add(_chapter(_comic, 4));
    final batch = await repository.export(items, ImportCancellation());
    addTearDown(batch.close);

    expect(batch.results.single.error, isNull);
    final archive = ZipDecoder().decodeBytes(
      await batch.results.single.file!.readAsBytes(),
    );
    final manifest = jsonDecode(
      utf8.decode(archive.findFile('oho-comic.json')!.content),
    ) as Map;
    expect((manifest['chapters'] as List).map((chapter) => chapter['id']), [
      '1',
      '3',
    ]);
    final pages = archive.files.where((file) => file.name.endsWith('.jpg'));
    expect(pages.map((file) => file.name), [
      '00001/00001.jpg',
      '00002/00001.jpg',
    ]);
    expect(pages.map((file) => file.content.last), [1, 3]);
  });

  test(
    'a removed selected chapter fails instead of exporting other chapters',
    () async {
      final items = await repository.selected({'comic-1', 'comic-3'});
      downloads.chapters.removeWhere((chapter) => chapter.id == 'comic-3');

      final batch = await repository.export(items, ImportCancellation());
      addTearDown(batch.close);

      expect(batch.results.single.file, isNull);
      expect(batch.results.single.error, contains('所选章节已发生变化'));
    },
  );

  test('checking all chapters exports the whole downloaded comic', () async {
    final items = await repository.selected({'comic-1', 'comic-2', 'comic-3'});
    final batch = await repository.export(items, ImportCancellation());
    addTearDown(batch.close);

    expect(items.single.chapterCount, 3);
    expect(batch.results.single.error, isNull);
    final archive = ZipDecoder().decodeBytes(
      await batch.results.single.file!.readAsBytes(),
    );
    expect(
      archive.files.where((file) => file.name.endsWith('.jpg')),
      hasLength(3),
    );
  });
}
