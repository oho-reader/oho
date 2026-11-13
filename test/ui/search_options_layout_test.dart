import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/search_repository.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/source_filter_dialog.dart';
import 'package:oho/ui/search/search_input.dart';
import 'package:oho/ui/app_theme.dart';

final _sort = SearchFilter({
  'key': 'sort',
  'label': 'Sort',
  'type': 'dropdown',
  'options': [
    for (var i = 0; i < 16; i++) {'value': '$i', 'label': 'Sorting option $i'},
  ],
});

class _Catalog extends ChangeNotifier implements SearchRepository {
  @override
  List<SearchSource> get entries => [
    SearchSource('source', 'Source', 'revision', filters: [_sort]),
  ];

  @override
  SearchSource get selected => entries.first;

  @override
  Map<String, Object?> filtersFor(String sourceId) => {'sort': '0'};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildAppTheme(
        ColorScheme.fromSeed(seedColor: Colors.pink, brightness: brightness),
      ),
      home: Scaffold(body: child),
    );

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'filter chips are compact with accessible targets in $brightness',
      (tester) async {
        var selected = false;
        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, update) => FilterChip(
                label: const Text('Warning'),
                selected: selected,
                onSelected: (value) => update(() => selected = value),
              ),
            ),
            brightness: brightness,
          ),
        );
        final chip = find.byType(FilterChip);
        final surface = find.descendant(
          of: chip,
          matching: find.byType(Material),
        );
        expect(tester.getSize(surface).height, lessThanOrEqualTo(36));
        expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(selected, isTrue);
        final colors = Theme.of(tester.element(chip)).colorScheme;
        final ink = tester.widget<Ink>(
          find.descendant(of: chip, matching: find.byType(Ink)),
        );
        expect(
          (ink.decoration as ShapeDecoration).color,
          colors.primaryContainer,
        );
      },
    );
  }

  testWidgets('source choices fit three short names on a narrow row', (
    tester,
  ) async {
    String? selectedId;
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 296,
          child: SearchSources(
            entries: const [
              SearchSource('a', 'Picacg', '1'),
              SearchSource('b', '漫画来源', '1'),
              SearchSource('c', '漫画选项', '1'),
            ],
            selectedId: 'a',
            onSelected: (id) => selectedId = id,
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('漫画选项')).dy,
      tester.getTopLeft(find.text('Picacg')).dy,
    );
    await tester.tap(find.text('漫画来源'));
    expect(selectedId, 'b');
  });

  testWidgets('source chip surfaces fill rows but leave the last row natural', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 296,
          child: SearchSources(
            entries: const [
              SearchSource('a', 'Picacg', '1'),
              SearchSource('b', '漫画来源', '1'),
              SearchSource('c', '漫画选项', '1'),
              SearchSource('d', 'LANraragi', '1'),
            ],
            selectedId: 'a',
            onSelected: (_) {},
          ),
        ),
      ),
    );
    Rect surface(String label) => tester.getRect(
      find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byType(ChoiceChip),
        ),
        matching: find.byType(Material),
      ),
    );
    final bounds = tester.getRect(find.byType(SearchSources));
    expect(surface('Picacg').left, bounds.left);
    expect(surface('漫画选项').right, closeTo(bounds.right, 0.001));
    expect(surface('LANraragi').left, bounds.left);
    expect(surface('LANraragi').right, lessThan(bounds.right));
    expect(surface('LANraragi').top, greaterThan(surface('Picacg').top));
  });

  testWidgets('search settings scroll together while confirm stays visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = _Catalog();
    addTearDown(catalog.dispose);
    SearchSelection? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<SearchSelection>(
                context: context,
                builder: (_) => SearchConditionsDialog(
                  catalog: catalog,
                  canSubmit: () => true,
                  filterEnabled: true,
                  matchCount: 6,
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final confirmY = tester.getTopLeft(find.text('确认')).dy;
    expect(find.text('启用').hitTestable(), findsNothing);
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(find.text('启用').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.text('确认')).dy, confirmY);
    expect(find.text('已过滤 6 项'), findsOneWidget);
    await tester.tap(find.text('启用'));
    await tester.pumpAndSettle();
    expect(find.text('未启用过滤'), findsNothing);
    expect(find.text('已过滤 6 项'), findsNothing);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(result?.sourceId, 'source');
    expect(result?.filterEnabled, isFalse);
    expect(result?.filters, {'sort': '0'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('search dialog cancels draft changes with a footer text button', (
    tester,
  ) async {
    final catalog = _Catalog();
    addTearDown(catalog.dispose);
    SearchSelection? result;
    var dismissed = false;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<SearchSelection>(
                context: context,
                builder: (_) => SearchConditionsDialog(
                  catalog: catalog,
                  canSubmit: () => false,
                  filterEnabled: true,
                  matchCount: 6,
                ),
              );
              dismissed = true;
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    final cancel = find.widgetWithText(TextButton, '取消');
    final confirm = find.widgetWithText(FilledButton, '确认');
    expect(cancel, findsOneWidget);
    expect(tester.getCenter(cancel).dx, lessThan(tester.getCenter(confirm).dx));
    expect(tester.getCenter(cancel).dy, tester.getCenter(confirm).dy);

    await tester.ensureVisible(find.text('启用'));
    await tester.tap(find.text('启用'));
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
    expect(result, isNull);
    expect(find.byType(SearchConditionsDialog), findsNothing);
  });

  for (final initiallyEnabled in [true, false]) {
    for (final useDialog in [true, false]) {
      testWidgets('filter status hides for unapplied changes '
          '(enabled: $initiallyEnabled, dialog: $useDialog)', (tester) async {
        final catalog = _Catalog();
        addTearDown(catalog.dispose);
        bool? applied;
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  if (useDialog) {
                    final result = await showDialog<SearchSelection>(
                      context: context,
                      builder: (_) => SearchConditionsDialog(
                        catalog: catalog,
                        canSubmit: () => true,
                        filterEnabled: initiallyEnabled,
                        matchCount: 6,
                      ),
                    );
                    applied = result?.filterEnabled;
                  } else {
                    final result = await showSourceFilters(
                      context,
                      groups: const [],
                      values: const {},
                      filterEnabled: initiallyEnabled,
                      matchCount: 6,
                    );
                    applied = result?.filterEnabled;
                  }
                },
                child: const Text('Open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final scroll = find.byType(SingleChildScrollView).first;
        await tester.ensureVisible(find.text('启用'));
        await tester.drag(scroll, const Offset(0, -1000));
        await tester.pumpAndSettle();
        final status = initiallyEnabled ? '已过滤 6 项' : '未启用过滤';
        expect(find.text(status), findsOneWidget);

        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        expect(find.text('已过滤 6 项'), findsNothing);
        expect(find.text('未启用过滤'), findsNothing);
        expect(applied, isNull);

        // Restoring the applied state makes its status accurate again.
        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        expect(find.text(status), findsOneWidget);
        await tester.tap(find.text('启用'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认'));
        await tester.pumpAndSettle();
        expect(applied, !initiallyEnabled);
      });
    }
  }

  testWidgets('source filters use a scrollable dialog with fixed actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final values = <String, Object?>{'sort': '0'};
    SourceFilterSelection? result;
    var dismissed = false;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showSourceFilters(
                context,
                groups: [_sort],
                values: values,
                filterEnabled: true,
                matchCount: 6,
              );
              dismissed = true;
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    final surface = find.descendant(
      of: find.byType(Dialog),
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.type == MaterialType.card,
      ),
    );
    final bounds = tester.getRect(surface);
    expect(bounds.center, const Offset(195, 320));
    expect(bounds.left, greaterThanOrEqualTo(16));
    expect(bounds.top, greaterThan(0));
    expect(bounds.bottom, lessThan(640));
    final cancel = find.widgetWithText(TextButton, '取消');
    final confirm = find.widgetWithText(FilledButton, '确认');
    final footerY = tester.getCenter(confirm).dy;
    expect(tester.getCenter(cancel).dx, lessThan(tester.getCenter(confirm).dx));
    await tester.tap(find.text('Sorting option 1'));
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(find.text('启用').hitTestable(), findsOneWidget);
    expect(tester.getCenter(confirm).dy, footerY);
    await tester.tap(find.text('启用'));
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
    expect(result, isNull);
    expect(values, {'sort': '0'});
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'source filter dialog keeps compact choices and applies selection',
    (tester) async {
      SourceFilterSelection? result;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showSourceFilters(
                  context,
                  groups: [_sort],
                  values: {'sort': '0'},
                  filterEnabled: true,
                  matchCount: 0,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final chip = find.byType(ChoiceChip).first;
      final surface = find.descendant(
        of: chip,
        matching: find.byType(Material),
      );
      expect(tester.getSize(surface).height, lessThanOrEqualTo(36));
      await tester.tap(find.text('Sorting option 1'));
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(result?.values, {'sort': '1'});
    },
  );
}
