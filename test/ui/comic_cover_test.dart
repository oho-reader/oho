import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/diagnostics_format.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/diagnostics.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/stores/imported_comics_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';

class _Store implements ImportedComicsStore {
  @override
  Future<List<StoredImportedComic>> findAll(Set<String> ids) async => [
    for (final id in ids)
      (
        id: id,
        title: 'Imported $id',
        pageCount: 1,
        importedAt: DateTime(2026),
        chapters: jsonEncode([
          {'id': 'chapter', 'title': 'Chapter', 'pageCount': 1},
        ]),
      ),
  ];

  @override
  Future<void> delete(Set<String> ids) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Imports extends ImportedComicsRepository {
  _Imports()
    : super(_Store(), Directory('unused'), removeDirectory: (_) async {});

  int reads = 0;
  Future<Uint8List> Function() read = () async => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aB1cAAAAASUVORK5CYII=',
  );

  @override
  Future<List<ImportedComic>> list() async => [
    for (var index = 0; index < 130; index++)
      ImportedComic(
        id: '$index',
        title: 'Imported $index',
        pageCount: 1,
        importedAt: DateTime(2026),
        chapters: const [
          ImportedChapterInfo(id: 'chapter', title: 'Chapter', pageCount: 1),
        ],
      ),
  ];

  @override
  ChapterContent chapter(ImportedComic comic, [String? chapterId]) =>
      _Chapter(() {
        reads++;
        return read();
      });
}

class _Cache extends ComicCache {
  bool get listening => hasListeners;
}

class _Downloads extends ChangeNotifier implements DownloadRepository {
  @override
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) => [];

  bool get listening => hasListeners;
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Chapter implements ChapterContent {
  _Chapter(this.read);
  final Future<Uint8List> Function() read;
  @override
  String get title => 'Chapter';
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) => read();
}

void main() {
  testWidgets('thumbnail swaps and removes borrowed repository listeners', (
    tester,
  ) async {
    final imports = _Imports();
    final summary = (await imports.list()).first.summary;
    final caches = [_Cache(), _Cache()];
    final downloads = [_Downloads(), _Downloads()];
    final repositories = [
      for (var index = 0; index < 2; index++)
        ComicRepository(
          local: imports,
          cache: caches[index],
          downloads: downloads[index],
        ),
    ];
    Widget page(int index) => MaterialApp(
      home: ComicThumbnail(content: repositories[index], summary: summary),
    );
    await tester.pumpWidget(page(0));
    await tester.pumpAndSettle();
    expect(caches[0].listening, isTrue);
    expect(downloads[0].listening, isTrue);
    await tester.pumpWidget(page(1));
    await tester.pumpAndSettle();
    expect(caches[0].listening, isFalse);
    expect(downloads[0].listening, isFalse);
    expect(caches[1].listening, isTrue);
    expect(downloads[1].listening, isTrue);
    await tester.pumpWidget(const SizedBox());
    for (var index = 0; index < 2; index++) {
      expect(caches[index].listening, isFalse);
      expect(downloads[index].listening, isFalse);
      expect(downloads[index].disposed, isFalse);
      await caches[index].close();
      downloads[index].dispose();
    }
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'cover fallbacks retain the loading background in $brightness',
      (tester) async {
        final colors = ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: brightness,
        );
        Future<void> pumpCover(ComicCover cover) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(colorScheme: colors),
              home: Scaffold(body: Center(child: cover)),
            ),
          );
          await tester.pumpAndSettle();
        }

        Finder background() => find.descendant(
          of: find.byType(ComicCover),
          matching: find.byType(ColoredBox),
        );

        await pumpCover(const ComicCover(loading: true));
        final loadingSize = tester.getSize(background());
        final loadingColor = tester.widget<ColoredBox>(background()).color;
        expect(loadingColor, colors.surfaceContainerHighest);
        expect(find.byIcon(Icons.broken_image_outlined), findsNothing);

        for (final cover in [
          const ComicCover(),
          ComicCover.snapshot(
            AsyncSnapshot<Uint8List?>.withError(
              ConnectionState.done,
              StateError('Cover request failed'),
            ),
          ),
          ComicCover(image: MemoryImage(Uint8List.fromList([0, 1, 2]))),
        ]) {
          await pumpCover(cover);
          expect(tester.widget<ColoredBox>(background()).color, loadingColor);
          expect(tester.getSize(background()), loadingSize);
          final icon = find.byIcon(Icons.broken_image_outlined);
          expect(icon, findsOneWidget);
          expect(tester.getCenter(icon), tester.getCenter(background()));
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  test('imported covers share requests and preserve byte identity', () async {
    final imports = _Imports();
    final content = ComicRepository(local: imports);
    final summary = (await imports.list()).first.summary;
    final first = content.thumbnail(summary);
    final second = content.thumbnail(summary);
    final bytes = await first;
    expect(await second, same(bytes));
    expect(content.cachedThumbnail(summary), same(bytes));
    expect(await content.thumbnail(summary), same(bytes));
    expect(imports.reads, 1);
  });

  test('failed imported cover reads can be retried', () async {
    final imports = _Imports();
    final read = imports.read;
    imports.read = () => Future.error(StateError('Read failed'));
    await expectLater(imports.cover('0'), throwsStateError);
    expect(imports.cachedCover('0'), isNull);
    imports.read = read;
    expect(await imports.cover('0'), isNotEmpty);
    expect(imports.reads, 2);
  });

  test('imported cover cache evicts least recently used entries', () async {
    final imports = _Imports();
    for (var index = 0; index < 128; index++) {
      await imports.cover('$index');
    }
    await imports.cover('0');
    await imports.cover('128');
    expect(imports.cachedCover('0'), isNotNull);
    expect(imports.cachedCover('1'), isNull);
    expect(imports.cachedCover('128'), isNotNull);
  });

  test('deleting an import discards its cached cover', () async {
    final imports = _Imports();
    final bytes = await imports.cover('0');
    await imports.delete({'0'});
    expect(imports.cachedCover('0'), isNull);
    expect(await imports.cover('0'), isNot(same(bytes)));
    expect(imports.reads, 2);
  });

  test('deleted in-flight covers cannot repopulate the cache', () async {
    final started = Completer<void>();
    final pending = Completer<Uint8List>();
    final imports = _Imports();
    final read = imports.read;
    imports.read = () {
      started.complete();
      return pending.future;
    };
    final oldRequest = imports.cover('0');
    await started.future;
    await imports.delete({'0'});
    imports.read = read;
    final fresh = await imports.cover('0');
    pending.complete(Uint8List.fromList([1]));
    await oldRequest;
    expect(imports.cachedCover('0'), same(fresh));
  });

  test('oversized imported covers are not retained', () async {
    final imports = _Imports()
      ..read = () async => Uint8List(32 * 1024 * 1024 + 1);
    await imports.cover('0');
    expect(imports.cachedCover('0'), isNull);
  });

  testWidgets('returning to imported thumbnails reuses the decoded image', (
    tester,
  ) async {
    final imports = _Imports();
    final summary = (await imports.list()).first.summary;
    // Warm the shared cache as on the first visit to Home.
    final log = AppLog(debugBuild: false, console: false);
    addTearDown(log.close);
    final content = ComicRepository(local: imports, log: log);
    final bytes = await content.thumbnail(summary);
    Widget page(bool active) => MaterialApp(
      home: TickerMode(
        enabled: active,
        child: ComicThumbnail(content: content, summary: summary),
      ),
    );
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    final firstImage = tester.widget<Image>(find.byType(Image)).image;
    expect(content.cachedThumbnail(summary), same(bytes));
    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(find.byType(Image)).image, firstImage);
    expect(imports.reads, 1);

    // Home can also be rebuilt after switching tabs.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(true));
    final cover = tester.widget<ComicCover>(find.byType(ComicCover));
    expect(cover.loading, isFalse);
    expect(cover.image, MemoryImage(bytes!));
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(find.byType(Image)).image, firstImage);
    expect(imports.reads, 1);
    final snapshot = await tester.runAsync(log.snapshot);
    final entries = decodeDiagnostics((lines: snapshot!.lines, debug: false));
    expect(entries.where(LogFilter().matches), isEmpty);
    expect(entries.where((e) => e.event == 'load_cover_completed'), isNotEmpty);
    expect(tester.takeException(), isNull);
  });
}
