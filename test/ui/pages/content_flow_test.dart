import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/content/comic_identity.dart';
import 'package:oho/content/reading_position.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/database/repositories/local.dart';
import 'package:oho/io/files/comics.dart';
import 'package:oho/library/favorites.dart';
import 'package:oho/library/history.dart';
import 'package:oho/ui/pages/favorites.dart';
import 'package:oho/ui/pages/history.dart';
import 'package:oho/local/catalog.dart';
import 'package:oho/preferences/reader.dart';
import 'package:oho/ui/pages/reader/reader.dart';
import 'package:oho/ui/widgets/comic_cover.dart';

import '../../support/local_archive.dart';
import '../../support/reader_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AppDatabase database;
  late LocalCatalog store;
  late Favorites favorites;
  late History history;
  late ReaderPreferences preferences;
  late LocalComic comic;
  late ComicIdentity identity;
  late int listId;
  late List<int> png;

  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(20, 20);
    png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_library_content_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    history = History(HistoryRepository(database));
    favorites = Favorites(FavoritesRepository(database));
    // Keep local file deletion independent so unavailable history can be tested.
    store = LocalCatalog(
      LocalCatalogRepository(database),
      ComicStorage(directory),
    );
    await store.initialize();
    comic = await store.importArchive(
      'comic.cbz',
      Stream.value(comicZip({'0.png': png, '1.png': png, '2.png': png})),
    );
    identity = ComicIdentity.local(comic.id);
    listId = await favorites.createList('Saved');
    preferences = await createReaderPreferences();
  });

  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> saveRecords() async {
    await favorites.add([FavoriteItem(identity, comic.title)], {listId});
    await history.save(
      comic: identity,
      chapterId: 'main',
      title: comic.title,
      pageCount: comic.pageCount,
      position: const ReadingPosition(pageIndex: 1),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          !tester.binding.hasScheduledFrame &&
          attempt > 10) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  for (final page in ['favorites', 'history']) {
    Future<void> start(WidgetTester tester, {bool withStore = true}) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final localComics = withStore ? store : null;
      await tester.pumpWidget(
        MaterialApp(
          home: page == 'favorites'
              ? FavoritesPage(
                  preferences: preferences,
                  store: favorites,
                  history: history,
                  localComics: localComics,
                )
              : HistoryPage(
                  preferences: preferences,
                  favorites: favorites,
                  history: history,
                  localComics: localComics,
                ),
        ),
      );
      await settle(tester);
    }

    testWidgets('$page resolves cover, resumes and prevents duplicate opens', (
      tester,
    ) async {
      await saveRecords();
      await start(tester);
      expect(find.text('comic'), findsOneWidget);
      expect(find.text('2/3'), findsOneWidget);
      expect(
        tester.widget<ComicCover>(find.byType(ComicCover)).image,
        isNotNull,
      );
      expect(find.byType(Image), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);

      // Both taps occur before the asynchronous content check finishes.
      await tester.tap(find.text('comic'));
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.byType(ReaderPage, skipOffstage: false), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
      await tester.pump();
      await tester.pageBack();
      await settle(tester);
      expect(find.byType(ReaderPage, skipOffstage: false), findsNothing);
      expect(find.text('3/3'), findsOneWidget);
      final saved = await tester.runAsync(() => history.find(identity));
      expect(saved!.pageIndex, 2);

      // The guard is released after the previous route and its writes finish.
      await tester.tap(find.text('comic'));
      await settle(tester);
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      expect(tester.takeException(), isNull);
    });

    for (final missing in ['record', 'files', 'source', 'store']) {
      testWidgets('$page keeps records when content is unavailable: $missing', (
        tester,
      ) async {
        if (missing == 'source') {
          // A matching ID from another source must not resolve to local content.
          identity = ComicIdentity('online', comic.id);
        }
        await tester.runAsync(() async {
          await saveRecords();
          if (missing == 'record') {
            await store.delete({comic.id});
          } else if (missing == 'files') {
            await Directory('${directory.path}/${comic.id}')
                .delete(recursive: true);
          }
        });
        await start(tester, withStore: missing != 'store');
        expect(find.text('comic'), findsOneWidget);
        expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
        await tester.tap(find.text('comic'));
        await settle(tester);
        expect(find.text('漫画内容不可用'), findsOneWidget);
        expect(find.byType(ReaderPage, skipOffstage: false), findsNothing);
        final snapshot = await tester.runAsync(favorites.load);
        expect(snapshot!.contains(identity), isTrue);
        final saved = await tester.runAsync(() => history.find(identity));
        expect(saved!.pageIndex, 1);
        expect(find.text('comic'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await settle(tester);
      });
    }
  }
}
