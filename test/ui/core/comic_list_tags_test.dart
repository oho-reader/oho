import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/ui/core/comics/actions.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_tags.dart';

final _display = SourceDisplay.fromJson({
  'fields': {
    'authors': {
      'label': 'Authors',
      'type': 'text',
      'action': 'list',
      'role': 'author',
    },
    'team': {'label': 'Team', 'type': 'text', 'action': 'search'},
    'genres': {'label': 'Genres', 'type': 'text', 'action': 'search'},
    'pages': {'label': 'Pages', 'type': 'text', 'action': 'none'},
  },
  'list': {
    'subtitle': ['authors'],
    'tags': ['genres'],
    'stats': ['pages'],
  },
  'detail': ['authors', 'team', 'genres', 'pages'],
  'capabilities': {
    'getComic': ['authors', 'team', 'genres', 'pages'],
  },
});

ComicSummary _comic({bool pages = true}) => ComicSummary.fromJson('site', {
  'id': 'one',
  'title': 'First',
  'fields': {
    'authors': {
      'state': 'value',
      'items': [
        {
          'text': 'Author',
          'target': {
            'opaque': {'artist': 17},
          },
        },
      ],
    },
    'team': {
      'state': 'value',
      'items': [
        {'text': 'Team', 'query': 'team:fixture'},
      ],
    },
    'genres': {
      'state': 'value',
      'items': [
        {'text': 'Adventure', 'query': 'genre:adventure'},
      ],
    },
    'pages': pages
        ? {
            'state': 'value',
            'items': [
              {'text': '42 P'},
            ],
          }
        : {'state': 'unavailable', 'reason': 'notProvidedByEndpoint'},
  },
});

class _Registry extends ChangeNotifier implements SourceRegistry {
  @override
  List<SearchSource> get searchable => const [SearchSource('site', 'Site', '')];
  @override
  List<CategorySource> get categorySources => const [
    CategorySource('site', 'Site', ''),
  ];
  @override
  String? tagSystem(String id) => null;
  @override
  SourceDisplay? display(String id) => id == 'site' ? _display : null;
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
  late _Registry registry;
  late _Sources sources;
  late List<ComicDisplayEntry> openedItems;
  setUp(() {
    registry = _Registry();
    sources = _Sources(registry);
    openedItems = [];
    addTearDown(registry.dispose);
    addTearDown(sources.dispose);
  });
  Future<void> mount(WidgetTester tester, Widget child) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        openComicItemProvider.overrideWithValue((
          context,
          ref,
          comic,
          item,
        ) async {
          openedItems.add(item);
        }),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  Widget row(
    ComicSummary comic, {
    ComicListScene scene = ComicListScene.source,
    VoidCallback? onOpen,
    VoidCallback? onLongPress,
  }) => ComicListItem(
    entry: ComicDisplay(registry, null).prepare([
      ComicListEntry(
        id: 'one',
        title: comic.title,
        summary: comic,
        cover: const SizedBox(),
        scene: scene,
        footer: 'Saved date',
        badge: 'Source name',
        onOpen: onOpen ?? () {},
      ),
    ]).single,
    onLongPress: onLongPress,
  );

  testWidgets('list uses declared slots and tag taps open the comic', (
    tester,
  ) async {
    var opened = false;
    var selected = false;
    await mount(
      tester,
      row(
        _comic(),
        onOpen: () => opened = true,
        onLongPress: () => selected = true,
      ),
    );
    expect(find.text('Author'), findsOneWidget);
    expect(find.text('Team'), findsNothing);
    expect(find.text('42 P'), findsOneWidget);
    expect(find.text('Saved date'), findsNothing);
    final position = tester.getCenter(find.text('Adventure'));
    await tester.tapAt(position);
    expect(opened, isTrue);
    expect(openedItems, isEmpty);
    await tester.longPressAt(position);
    expect(selected, isTrue);
  });

  testWidgets('library scene uses app footer without changing source content', (
    tester,
  ) async {
    final comic = _comic();
    await mount(tester, row(comic, scene: ComicListScene.library));
    expect(find.text('Saved date'), findsOneWidget);
    expect(find.text('Source name'), findsOneWidget);
    expect(find.text('42 P'), findsNothing);
    expect(find.text('Author'), findsOneWidget);
    expect(find.text('Adventure'), findsOneWidget);
    expect(comic.fields['pages']!.items.single.text, '42 P');
  });

  testWidgets(
    'unavailable response fields are not enriched from viewed details',
    (tester) async {
      await mount(tester, row(_comic()));
      expect(find.text('42 P'), findsOneWidget);
      await mount(tester, row(_comic(pages: false)));
      expect(find.text('42 P'), findsNothing);
      expect(find.text('Author'), findsOneWidget);
    },
  );

  testWidgets(
    'detail actions follow field declaration and preserve opaque payloads',
    (tester) async {
      final comic = _comic();
      final projection = ComicProjection.from(comic, _display);
      final items = [for (final field in projection.detail) ...field.items];
      await mount(
        tester,
        ComicTags(
          items: items,
          compact: false,
          canOpen: (item) => ComicDisplay(registry, null).canOpen(comic, item),
          onOpen: openedItems.add,
        ),
      );
      await tester.tap(find.text('Author'));
      expect(openedItems.last.action, 'list');
      expect(openedItems.last.target, {
        'opaque': {'artist': 17},
      });
      await tester.tap(find.text('Team'));
      expect(openedItems.last.action, 'search');
      expect(openedItems.last.query, 'team:fixture');
      await tester.tap(find.text('42 P'));
      expect(openedItems.length, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
