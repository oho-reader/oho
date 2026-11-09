import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/actions.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/tags.dart';

class _Registry extends ChangeNotifier implements SourceRegistry {
  @override
  List<SearchSource> get searchable => const [SearchSource('site', 'Site', '')];

  @override
  List<CategorySource> get categorySources => const [];

  @override
  String? tagSystem(String id) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources extends ChangeNotifier implements SourceRepository {
  _Sources(this.registry);

  @override
  final SourceRegistry registry;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const tag = ComicTag(
    name: 'Adventure',
    kind: 'genre',
    searchQuery: 'Adventure',
  );
  const comic = ComicSummary(
    sourceId: 'site',
    id: 'one',
    title: 'First',
    tags: [tag],
  );
  late _Registry registry;
  late _Sources sources;
  late List<ComicTag> openedTags;

  setUp(() {
    registry = _Registry();
    sources = _Sources(registry);
    openedTags = [];
    addTearDown(registry.dispose);
    addTearDown(sources.dispose);
  });

  Future<void> mount(WidgetTester tester, Widget child) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        sourceCatalogProvider.overrideWithValue(sources),
        openComicTagProvider.overrideWithValue((
          context,
          ref,
          comic,
          tag,
        ) async {
          openedTags.add(tag);
        }),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );

  testWidgets('list tag taps open the comic instead of tag navigation', (
    tester,
  ) async {
    var comicOpened = false;
    var selectionStarted = false;
    await mount(
      tester,
      ComicListItem(
        entry: ComicListEntry(
          id: 'one',
          title: 'First',
          summary: comic,
          cover: const SizedBox(),
          onOpen: () => comicOpened = true,
        ),
        onLongPress: () => selectionStarted = true,
      ),
    );
    expect(find.text('Adventure'), findsOneWidget);
    final tagPosition = tester.getCenter(find.text('Adventure'));
    await tester.tapAt(tagPosition);
    expect(comicOpened, isTrue);
    expect(openedTags, isEmpty);
    await tester.longPressAt(tagPosition);
    expect(selectionStarted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail metadata tags still navigate', (tester) async {
    await mount(
      tester,
      const ComicTags(comic: comic, compact: false, groupLabel: 'Genre'),
    );
    await tester.tap(find.text('Adventure'));
    expect(openedTags, [tag]);
    expect(tester.takeException(), isNull);
  });
}
