import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/ui/comic_detail/comic_detail_header.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/settings/settings_page.dart';
import 'package:oho/ui/app_theme.dart';

final _summary = ComicSummary.fromJson('site', {
  'id': 'comic',
  'title': 'A comic title',
  'fields': {
    for (final entry in {
      'author': 'Author name',
      'updated': '2026-11-09',
      'genre': 'Comedy',
    }.entries)
      entry.key: {
        'state': 'value',
        'items': [
          {'text': entry.value},
        ],
      },
  },
});
final _display = SourceDisplay.fromJson({
  'fields': {
    for (final entry in {
      'author': 'Author',
      'updated': 'Updated',
      'genre': 'Genre',
    }.entries)
      entry.key: {'label': entry.value, 'type': 'text', 'action': 'none'},
  },
  'list': {
    'subtitle': ['author'],
    'tags': ['genre'],
  },
  'detail': ['author', 'updated', 'genre'],
  'capabilities': {},
});

class _Registry extends ChangeNotifier implements SourceRegistry {
  @override
  SourceDisplay? display(String id) => _display;
  @override
  String? tagSystem(String id) => null;
  @override
  List<SearchSource> get searchable => const [];
  @override
  List<CategorySource> get categorySources => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources extends ChangeNotifier implements SourceRepository {
  @override
  final SourceRegistry registry = _Registry();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  void dispose() {
    registry.dispose();
    super.dispose();
  }
}

class _Detail extends ChangeNotifier implements ComicDetailViewModel {
  @override
  ComicDetails get details => ComicDetails(
    _summary,
    description: 'First line.\nSecond line.\nThird line.\nFourth line.',
    status: 'Completed',
  );

  @override
  bool get canComment => true;
  @override
  bool get isGallery => false;
  @override
  bool get loadingDetails => false;
  @override
  Object? get detailError => null;
  @override
  bool get loadingChapters => false;
  @override
  bool get descending => false;
  @override
  bool get hasChapterGroups => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _noop() {}

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final sources = _Sources();
  addTearDown(sources.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      child: MaterialApp(
        theme: buildAppTheme(
          ColorScheme.fromSeed(seedColor: Colors.pink, brightness: brightness),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _header(_Detail controller, VoidCallback onRead) => Scaffold(
  body: SingleChildScrollView(
    child: ComicDetailHeader(
      controller: controller,
      previous: null,
      isFavorite: false,
      queued: false,
      queueReady: true,
      favoritesReady: true,
      canDownload: true,
      historyLoading: false,
      editingReadLater: false,
      editingFavorite: false,
      coverKey: 'cover',
      informationKey: 'information',
      loadCover: () async => null,
      onCover: _noop,
      onReadLater: _noop,
      onFavorite: _noop,
      onComments: _noop,
      onDownload: _noop,
      onRead: onRead,
      onReadFromBeginning: _noop,
    ),
  ),
);

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('detail metadata fits the first screen in $brightness', (
      tester,
    ) async {
      final controller = _Detail();
      addTearDown(controller.dispose);
      var reads = 0;
      await _mount(
        tester,
        _header(controller, () => reads++),
        brightness: brightness,
      );
      expect(tester.getBottomLeft(find.text('Completed')).dy, lessThan(680));
      expect(tester.getBottomLeft(find.text('章节')).dy, lessThan(740));
      final read = find.widgetWithText(FilledButton, '开始阅读');
      expect(tester.getSize(read).height, greaterThanOrEqualTo(48));
      await tester.tap(read);
      expect(reads, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('narrow detail keeps system text scaling and actions usable', (
    tester,
  ) async {
    final controller = _Detail();
    addTearDown(controller.dispose);
    await _mount(tester, _header(controller, _noop), width: 320, scale: 2);
    final context = tester.element(find.text('简介'));
    expect(MediaQuery.textScalerOf(context).scale(14), 28);
    await tester.ensureVisible(find.text('Completed'));
    await tester.pumpAndSettle();
    expect(find.text('Completed').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings rows use compact text with full touch targets', (
    tester,
  ) async {
    await _mount(
      tester,
      const SettingsPage(
        onOpenAppearanceSettings: _noop,
        onOpenBrowsingSettings: _noop,
        onOpenReaderSettings: _noop,
        onOpenDownloadSettings: _noop,
        onOpenSources: _noop,
        onOpenAbout: _noop,
      ),
    );
    final row = find.widgetWithText(ListTile, '外观与布局');
    expect(tester.getSize(row).height, inInclusiveRange(48, 52));
    final text = tester.widget<RichText>(
      find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is RichText && widget.text.toPlainText() == '外观与布局',
        ),
      ),
    );
    expect(text.text.style!.fontSize, 14);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shared comic rows remove excess spacing without shrinking text',
    (tester) async {
      await _mount(
        tester,
        Scaffold(
          body: Column(
            children: [
              ComicListItem(
                entry: ComicListEntry(
                  id: 'comic',
                  title: _summary.title,
                  summary: _summary,
                  cover: const SizedBox(),
                  onOpen: _noop,
                ),
              ),
            ],
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(ComicListItem)).height,
        lessThanOrEqualTo(144),
      );
      expect(
        tester.widget<Text>(find.text(_summary.title)).style!.fontSize,
        14,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
