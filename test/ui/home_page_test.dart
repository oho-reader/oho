import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/read_later_repository.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/home/home_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/downloads/downloads_view_model.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

class _ReadLater implements ReadLaterRepository {
  _ReadLater(this.comics);
  final List<ComicSummary> comics;

  @override
  Stream<List<ComicSummary>> watch() => Stream.value(comics);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Comics extends ComicRepository {
  @override
  Future<Uint8List?> thumbnail(ComicSummary summary) async => null;

  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      _directory();

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    if (comic.source != 'local') throw StateError('Source unavailable');
    return _Chapter('Imported chapter');
  }
}

ChapterDirectory _directory() => ChapterDirectory(
  (_) async => {
    'items': [
      {'id': 'chapter', 'title': 'Chapter', 'order': 0},
    ],
    'nextCursor': null,
  },
);

class _Chapter implements ChapterContent {
  _Chapter(this.title);
  @override
  final String title;
  @override
  int get pageCount => 1;
  @override
  Future<Uint8List> readPage(int index) async =>
      throw StateError('Image unavailable');
}

class _Downloads implements DownloadRepository {
  @override
  ChapterDirectory directory(ComicIdentity comic) => _directory();

  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async =>
      _Chapter('Downloaded chapter');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReaderSettings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings();
}

class _Preferences implements PreferencesStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('previews contain only the first ten distinct comics', () async {
    final comics = List.generate(
      15,
      (index) => ComicSummary(sourceId: 'site', id: '$index', title: '$index'),
    );
    final container = ProviderContainer(
      overrides: [
        readLaterRepositoryProvider.overrideWithValue(
          _ReadLater([comics.first, ...comics]),
        ),
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(
      homePreviewProvider(HomeCard.readLater),
      (_, _) {},
    );
    addTearDown(subscription.close);
    final preview = await container.read(
      homePreviewProvider(HomeCard.readLater).future,
    );
    expect(preview.map((comic) => comic.id), List.generate(10, (i) => '$i'));
  });

  for (final local in [false, true]) {
    testWidgets(
      'local card opens ${local ? 'imported' : 'downloaded'} thumbnails in the reader',
      (tester) async {
        final opened = <HomeDestination>[];
        final comic = ComicSummary(
          sourceId: local ? 'local' : 'site',
          id: 'one',
          title: 'First',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesStoreProvider.overrideWithValue(_Preferences()),
              comicRepositoryProvider.overrideWithValue(_Comics()),
              downloadRepositoryProvider.overrideWithValue(_Downloads()),
              downloadsViewModelProvider(null).overrideWithValue(null),
              downloadedChaptersProvider.overrideWith(
                (ref) => Stream.value([]),
              ),
              homePreviewProvider(HomeCard.localComics)
                  .overrideWith((ref) => Stream.value([comic])),
              readerSettingsProvider.overrideWith(_ReaderSettings.new),
            ],
            child: MaterialApp(
              home: Scaffold(body: HomePage(onOpen: opened.add)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ComicThumbnail));
        await tester.pumpAndSettle();

        expect(opened, isEmpty);
        expect(find.byType(ComicDetailPage), findsNothing);
        expect(find.byType(ReaderPage), findsOneWidget);
        expect(
          tester.widget<ReaderPage>(find.byType(ReaderPage)).chapter.title,
          local ? 'Imported chapter' : 'Downloaded chapter',
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(ReaderPage), findsNothing);
      },
    );

    testWidgets(
      local
          ? 'local thumbnail attempts reading without opening the card'
          : 'remote thumbnail opens details without opening the card',
      (tester) async {
        final opened = <HomeDestination>[];
        final comic = ComicSummary(
          sourceId: local ? 'local' : 'site',
          id: 'one',
          title: 'First',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesStoreProvider.overrideWithValue(_Preferences()),
              comicRepositoryProvider.overrideWithValue(_Comics()),
              readLaterRepositoryProvider.overrideWithValue(
                _ReadLater([comic]),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(body: HomePage(onOpen: opened.add)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ComicThumbnail));
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
        if (local) {
          expect(find.text('漫画内容不可用'), findsOneWidget);
          expect(find.byType(ComicDetailPage), findsNothing);
        } else {
          expect(find.byType(ComicDetailPage), findsOneWidget);
          expect(
            tester
                .widget<ComicDetailPage>(find.byType(ComicDetailPage))
                .summary
                .identity
                .key,
            comic.identity.key,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
