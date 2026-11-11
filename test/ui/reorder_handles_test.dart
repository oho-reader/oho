import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/preferences/home.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/favorites/management.dart';
import 'package:oho/ui/settings/home.dart';
import 'package:oho/ui/sources/page.dart';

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
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byIcon(Icons.drag_handle).first),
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
  testWidgets('favorite folders can be reordered after holding the handle', (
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

  testWidgets('home columns can be reordered after holding the handle', (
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
    await holdAndDrag(tester, 200);
    expect(settings.order.take(2), [original[1], original[0]]);
    await settings.saved;
  });

  testWidgets('sources stay visible while their order is being saved', (
    tester,
  ) async {
    final sources = _Sources()..reorderGate = Completer<void>();
    addTearDown(sources.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceCatalogProvider.overrideWithValue(sources)],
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
        overrides: [sourceCatalogProvider.overrideWithValue(sources)],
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
        overrides: [sourceCatalogProvider.overrideWithValue(sources)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );
    await holdAndDrag(tester, 140);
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
