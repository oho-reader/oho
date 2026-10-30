import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/ui/sources/source_settings_page.dart';
import 'package:oho/ui/sources/sources_page.dart';

import '../../support/source_fixture.dart';
import '../../support/source_secrets.dart';

Future<void> settlePlugin(WidgetTester tester) async {
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    if (find.byType(LinearProgressIndicator).evaluate().isEmpty) return;
  }
  fail('Plugin operation did not finish');
}

Future<void> closeCatalog(WidgetTester tester, SourceService catalog) async {
  await tester.pumpWidget(const SizedBox.shrink());
  var closed = false;
  final closing = catalog.close().then((_) => closed = true);
  for (var i = 0; i < 100 && !closed; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(
    closed,
    isTrue,
    reason:
        'Catalog operations must finish while FakeAsync is still being pumped',
  );
  await closing;
}

void main() {
  late Directory directory;
  late AppDatabase database;
  late SourceService catalog;
  var closedInTest = false;
  setUp(() async {
    closedInTest = false;
    directory = await Directory.systemTemp.createTemp('oho_source_ui_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    catalog = SourceService(
      SourcesModel(SourcesRepository(database), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: SourceFixture().start,
    );
    await catalog.initialize();
    const script = sourceFixture;
    await catalog.install(
      await SourceImport.read('fixture.js', Stream.value(utf8.encode(script))),
    );
  });
  tearDown(() async {
    if (!closedInTest) await catalog.close();
    await database.close();
    await directory.delete(recursive: true);
  });

  testWidgets(
    'Declared components save settings, hide secrets and execute source actions',
    (tester) async {
      final plugin = await tester.runAsync(() => catalog.load('example.demo'));
      await tester.pumpWidget(
        MaterialApp(
          home: SourceSettingsPage(catalog: catalog, plugin: plugin!),
        ),
      );
      await settlePlugin(tester);
      expect(find.text('Image CDN'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      await tester.tap(find.text('Test plugin'));
      await settlePlugin(tester);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Plugin is working'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await settlePlugin(tester);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alternative').last);
      await settlePlugin(tester);
      expect(
        tester
            .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
            .value,
        'https://cdn.example.org',
      );
      await tester.tap(find.text('Access token'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isTrue,
      );
      await tester.enterText(find.byType(TextField), 'hidden-token');
      await tester.tap(find.text('保存'));
      await settlePlugin(tester);
      await tester.pumpAndSettle();
      expect(find.text('hidden-token'), findsNothing);
      expect(find.text('已设置'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await closeCatalog(tester, catalog);
      closedInTest = true;
    },
  );

  testWidgets('Dragging source handles updates the shared persistent order', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await catalog.install(
        await SourceImport.read(
          'second.js',
          Stream.value(
            utf8.encode(
              sourceFixture.replaceAll('example.demo', 'example.second'),
            ),
          ),
        ),
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceCatalogProvider.overrideWithValue(catalog)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );
    final handles = find.byType(ReorderableDragStartListener);
    expect(handles, findsNWidgets(2));
    final target = tester.getCenter(handles.first);
    final gesture = await tester.startGesture(tester.getCenter(handles.last));
    await tester.pump();
    await gesture.moveTo(target);
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 500));
    await settlePlugin(tester);
    await tester.pumpAndSettle();
    expect(catalog.installed.map((s) => s.manifest.id), [
      'example.second',
      'example.demo',
    ]);
    final reloaded = SourcesModel(
      SourcesRepository(database),
      secrets: MemorySourceSecrets(),
    );
    for (final row
        in await tester.runAsync(() => reloaded.list()) ?? <SourceData>[]) {
      reloaded.remember(row);
    }
    expect(reloaded.installed.map((s) => s.manifest.id), [
      'example.second',
      'example.demo',
    ]);
    reloaded.dispose();
    expect(tester.takeException(), isNull);
    await closeCatalog(tester, catalog);
    closedInTest = true;
  });

  testWidgets('Source page enables, disables and removes installed plugins', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sourceCatalogProvider.overrideWithValue(catalog)],
        child: const MaterialApp(home: SourcesPage()),
      ),
    );
    expect(find.text('Demo source'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await settlePlugin(tester);
    expect(catalog.installed.single.enabled, isFalse);
    await tester.tap(find.byType(Switch));
    await settlePlugin(tester);
    expect(catalog.installed.single.enabled, isTrue);
    await tester.tap(find.byTooltip('移除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('确认'));
    await settlePlugin(tester);
    expect(catalog.installed, isEmpty);
    expect(find.text('暂无漫画源'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await closeCatalog(tester, catalog);
    closedInTest = true;
  });
}
