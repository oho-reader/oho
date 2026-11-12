import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/header.dart';
import 'package:oho/ui/comic_detail/view_model.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/settings/page.dart';
import 'package:oho/ui/theme.dart';

const _summary = ComicSummary(
  sourceId: 'site',
  id: 'comic',
  title: 'A comic title',
  subtitle: 'Author name',
  tags: [
    ComicTag(kind: 'author', name: 'Author name', group: 'Author'),
    ComicTag(kind: 'metadata', name: '2026-11-09', group: 'Updated'),
    ComicTag(kind: 'genre', name: 'Comedy', group: 'Genre'),
  ],
);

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
  await tester.pumpWidget(
    ProviderScope(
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
