import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/preferences/home_preferences.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/favorites/favorite_management.dart';
import 'package:oho/ui/settings/home_settings_page.dart';
import 'package:oho/ui/sources/sources_page.dart';
import 'package:oho/ui/sources/source_settings.dart';
import 'package:oho/ui/app_theme.dart';

class _Preferences implements PreferencesStore {
  @override
  Future<void> setString(String key, String value) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registry extends ChangeNotifier implements SourceRegistry {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources extends ChangeNotifier implements SourceRepository {
  @override
  final registry = _Registry();

  @override
  List<InstalledSource> installed = [
    for (final name in ['One', 'Two'])
      InstalledSource(
        SourceManifest({'id': name, 'name': name, 'version': '1.0.0'}),
        enabled: true,
      ),
  ];

  Completer<void>? reorderGate;

  @override
  Future<void> reorder(List<String> ids) async {
    await reorderGate?.future;
    installed = [
      for (final id in ids)
        installed.singleWhere((source) => source.manifest.id == id),
    ];
    registry.notifyListeners();
  }

  @override
  void dispose() {
    registry.dispose();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> holdAndDrag(
  WidgetTester tester,
  double distance, {
  bool settleAfterDrop = true,
  Finder? target,
  bool pressable = true,
}) async {
  expect(
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .proxyDecorator,
    buildReorderProxy,
  );
  final pressedColor = reorderPressColor(
    tester.element(target ?? find.text('One')),
  );
  final gesture = await tester.startGesture(
    tester.getCenter(target ?? find.text('One')),
  );
  await tester.pump();
  expect(
    find.byWidgetPredicate(
      (widget) => widget is ColoredBox && widget.color == pressedColor,
    ),
    pressable ? findsOneWidget : findsNothing,
  );
  await tester.pump(const Duration(seconds: 1));
  expect(find.text('拖动排序'), findsNothing);
  await gesture.moveBy(const Offset(0, 24));
  await tester.pump();
  for (var step = 0; step < 10; step++) {
    await gesture.moveBy(Offset(0, distance / 10));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
  await gesture.up();
  if (settleAfterDrop) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }
}

void main() {
  testWidgets('favorite folders can be reordered after holding the title', (
    tester,
  ) async {
    List<String>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: FavoriteOrderPage(
          title: 'Folders',
          items: const {'one': 'One', 'two': 'Two'},
          onSave: (ids) async => saved = [...ids],
        ),
      ),
    );
    await holdAndDrag(tester, 100);
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, ['two', 'one']);
  });

  testWidgets('home columns can be reordered after holding the title', (
    tester,
  ) async {
    final settings = HomePreferences(store: _Preferences());
    addTearDown(settings.dispose);
    final original = settings.order;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [homePreferencesProvider.overrideWithValue(settings)],
        child: const MaterialApp(home: HomeSettingsPage()),
      ),
    );
    await holdAndDrag(tester, 200, target: find.text(original.first.label));
    expect(settings.order.take(2), [original[1], original[0]]);
    await settings.saved;
  });

  testWidgets('home switches do not start reordering when held', (
    tester,
  ) async {
    final settings = HomePreferences(store: _Preferences());
    addTearDown(settings.dispose);
    final original = settings.order.toList();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [homePreferencesProvider.overrideWithValue(settings)],
        child: const MaterialApp(home: HomeSettingsPage()),
      ),
    );
    await holdAndDrag(
      tester,
      200,
      target: find.text('显示此栏目').first,
      pressable: false,
    );
    expect(settings.order, original);
    final visible = settings.isVisible(original.first);
    await tester.tap(find.text('显示此栏目').first);
    await tester.pumpAndSettle();
    expect(settings.isVisible(original.first), !visible);
    await settings.saved;
  });

  testWidgets('source titles still expand on tap and buttons do not reorder', (
    tester,
  ) async {
    final sources = _Sources();
    addTearDown(sources.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );
    final rowInk = find.ancestor(
      of: find.text('One'),
      matching: find.byType(InkWell),
    );
    expect(rowInk, findsOneWidget);
    // The press feedback covers the header, including its trailing actions.
    expect(
      find.descendant(of: rowInk, matching: find.byIcon(Icons.delete_outline)),
      findsOneWidget,
    );
    expect(
      tester
          .getRect(rowInk)
          .contains(tester.getCenter(find.byIcon(Icons.drag_handle).first)),
      isTrue,
    );
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSettings), findsOneWidget);
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSettings), findsNothing);

    for (final icon in [Icons.power_settings_new, Icons.delete_outline]) {
      await holdAndDrag(
        tester,
        140,
        target: find.byIcon(icon).first,
        pressable: false,
      );
      expect(sources.installed.map((source) => source.manifest.id), [
        'One',
        'Two',
      ]);
      expect(find.byType(SourceSettings), findsNothing);
    }
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('移除漫画源？'), findsOneWidget);
    expect(find.byType(SourceSettings), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets('sources stay visible while their order is being saved', (
    tester,
  ) async {
    final sources = _Sources()..reorderGate = Completer<void>();
    addTearDown(sources.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );

    await holdAndDrag(tester, 140, settleAfterDrop: false);
    expect(find.text('One').hitTestable(), findsOneWidget);
    expect(find.text('Two').hitTestable(), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    expect(sources.installed.first.manifest.id, 'One');
    expect(find.byType(SourceSettings), findsNothing);

    // Registry notifications during persistence must not restore the old order.
    sources.registry.notifyListeners();
    await tester.pump();
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );

    sources.reorderGate!.complete();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    expect(sources.installed.map((source) => source.manifest.id), [
      'Two',
      'One',
    ]);
  });

  testWidgets('failed source reorders show feedback and allow retry', (
    tester,
  ) async {
    final sources = _Sources()..reorderGate = Completer<void>();
    addTearDown(sources.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );

    await holdAndDrag(tester, 140, settleAfterDrop: false);
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    sources.reorderGate!.completeError(StateError('Could not save order'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save order'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('One')).dy,
      lessThan(tester.getTopLeft(find.text('Two')).dy),
    );

    sources.reorderGate = null;
    await holdAndDrag(tester, 140);
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
  });

  testWidgets('sources can be reordered after holding the handle', (
    tester,
  ) async {
    final sources = _Sources();
    addTearDown(sources.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );
    await holdAndDrag(
      tester,
      140,
      target: find.byIcon(Icons.drag_handle).first,
    );
    expect(
      tester.getTopLeft(find.text('Two')).dy,
      lessThan(tester.getTopLeft(find.text('One')).dy),
    );
    expect(sources.installed.map((source) => source.manifest.id), [
      'Two',
      'One',
    ]);
  });
}
