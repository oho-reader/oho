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
  late SourceFixture fixture;
  var closedInTest = false;
  setUp(() async {
    closedInTest = false;
    directory = await Directory.systemTemp.createTemp('oho_source_ui_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    fixture = SourceFixture();
    catalog = SourceService(
      SourcesModel(SourcesRepository(database), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: fixture.start,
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
    'Settings are drafts; actions preview them and only confirmation commits',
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
      expect(find.textContaining('能力：'), findsNothing);
      expect(find.textContaining('example.demo ·'), findsNothing);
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
      final token = find.byKey(const ValueKey('token'));
      expect(tester.widget<TextField>(token).obscureText, isTrue);
      await tester.enterText(token, 'hidden-token');
      expect(
        await tester.runAsync(() => plugin.settingValue('cdn')),
        'https://example.org',
      );
      expect(
        await tester.runAsync(() => plugin.settingValue('highQuality')),
        isTrue,
      );
      expect(await tester.runAsync(() => plugin.settingValue('token')), isNull);
      final revision = catalog.explore.single.revision;
      await tester.tap(find.text('Test plugin'));
      await settlePlugin(tester);
      expect(find.text('Plugin is working'), findsOneWidget);
      expect(fixture.actionValues, {
        'cdn': 'https://cdn.example.org',
        'highQuality': false,
        'token': 'hidden-token',
      });
      expect(await tester.runAsync(() => plugin.settingValue('token')), isNull);
      expect(
        await tester.runAsync(
          () => catalog.model.state('example.demo', 'testCount'),
        ),
        isNull,
      );
      expect(catalog.explore.single.revision, revision);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.tap(find.text('确认更改'));
      await settlePlugin(tester);
      expect(
        await tester.runAsync(() => plugin.settingValue('cdn')),
        'https://cdn.example.org',
      );
      expect(
        await tester.runAsync(() => plugin.settingValue('highQuality')),
        isFalse,
      );
      expect(
        await tester.runAsync(() => plugin.settingValue('token')),
        'hidden-token',
      );
      expect(catalog.explore.single.revision, isNot(revision));
      expect(tester.widget<TextField>(token).obscureText, isTrue);
      await tester.tap(find.byTooltip('显示'));
      await tester.pump();
      expect(tester.widget<TextField>(token).obscureText, isFalse);

      expect(tester.takeException(), isNull);
      await closeCatalog(tester, catalog);
      closedInTest = true;
    },
  );

  testWidgets(
    'Leaving drafts prompts to discard; failed tests do not block confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final plugin = (await tester.runAsync(
        () => catalog.load('example.demo'),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        SourceSettingsPage(catalog: catalog, plugin: plugin),
                  ),
                ),
                child: const Text('打开设置'),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('打开设置'));
        await tester.pumpAndSettle();
        await settlePlugin(tester);
      }

      final token = find.byKey(const ValueKey('token'));
      await open();
      await tester.enterText(token, 'discard-me');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的更改？'), findsOneWidget);
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(token).controller!.text, 'discard-me');
      expect(await tester.runAsync(() => plugin.settingValue('token')), isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('放弃更改'));
      await tester.pumpAndSettle();
      expect(find.text('打开设置'), findsOneWidget);
      await open();
      expect(tester.widget<TextField>(token).controller!.text, isEmpty);
      await tester.enterText(token, 'confirmed-despite-offline');
      fixture.failAction = true;
      await tester.tap(find.text('Test plugin'));
      await settlePlugin(tester);
      expect(find.textContaining('Connection failed'), findsOneWidget);
      await tester.tap(find.text('确认更改'));
      await settlePlugin(tester);
      expect(
        await tester.runAsync(() => plugin.settingValue('token')),
        'confirmed-despite-offline',
      );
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
    await tester.longPress(find.byType(ListTile).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('禁用'));
    await settlePlugin(tester);
    await tester.pumpAndSettle();
    expect(catalog.installed.last.enabled, isFalse);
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
    final tileFinder = find.byType(ListTile);
    expect(find.text('Demo source'), findsOneWidget);
    expect(
      find.text(catalog.installed.single.manifest.version),
      findsOneWidget,
    );
    expect(find.textContaining('example.demo'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(
      tester.getCenter(find.byIcon(Icons.drag_handle)).dx,
      lessThan(tester.getCenter(find.text('Demo source')).dx),
    );
    expect(tester.widget<ListTile>(tileFinder).onTap, isNotNull);

    Future<void> openMenu() async {
      await tester.longPress(find.text('Demo source'));
      await tester.pumpAndSettle();
    }

    await openMenu();
    expect(find.text('禁用'), findsOneWidget);
    expect(find.text('移除'), findsOneWidget);
    await tester.tap(find.text('禁用'));
    await settlePlugin(tester);
    await tester.pumpAndSettle();
    expect(catalog.installed.single.enabled, isFalse);
    final tile = tester.widget<ListTile>(tileFinder);
    final disabledColor = Theme.of(tester.element(tileFinder)).disabledColor;
    expect(tile.textColor, disabledColor);
    expect(tile.iconColor, disabledColor);
    expect(tile.onTap, isNull);
    await tester.tap(find.text('Demo source'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSettingsPage), findsNothing);
    await openMenu();
    expect(find.text('禁用'), findsNothing);
    await tester.tap(find.text('启用'));
    await settlePlugin(tester);
    await tester.pumpAndSettle();
    expect(catalog.installed.single.enabled, isTrue);
    expect(tester.widget<ListTile>(tileFinder).textColor, isNull);

    await tester.tap(find.text('Demo source'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceSettingsPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await settlePlugin(tester);

    await openMenu();
    await tester.tap(find.text('移除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('移除漫画源？'), findsOneWidget);
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect((dialog.content! as Text).data, 'Demo source');
    await tester.tap(find.text('取消'));
    await settlePlugin(tester);
    await tester.pumpAndSettle();
    expect(catalog.installed, hasLength(1));
    await openMenu();
    await tester.tap(find.text('移除'));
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
