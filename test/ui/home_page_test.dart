import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/repositories/read_later.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/comic_detail/page.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/home/page.dart';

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
        readLaterProvider.overrideWithValue(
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
              comicsProvider.overrideWithValue(_Comics()),
              readLaterProvider.overrideWithValue(_ReadLater([comic])),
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
