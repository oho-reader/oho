import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/ui/sources/source_settings_page.dart';

import '../../support/source_fixture.dart';
import '../../support/source_secrets.dart';

void main() {
  // Secret editing must neither expose stored credentials nor require a second
  // global confirmation before an authentication action sees the saved value.
  testWidgets(
    'Secret edits save individually and actions use the active session',
    (tester) async {
      await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'oho_settings_',
        );
        final database = AppDatabase.withExecutor(NativeDatabase.memory());
        final fixture = SourceFixture();
        final catalog = SourceService(
          SourcesModel(
            SourcesRepository(database),
            secrets: MemorySourceSecrets(),
          ),
          directory,
          runtimeFactory: fixture.start,
        );
        addTearDown(() async {
          await catalog.close();
          await database.close();
          await directory.delete(recursive: true);
        });
        await catalog.initialize();
        await catalog.install(
          await SourceImport.read(
            'demo.js',
            Stream.value(utf8.encode(sourceFixture)),
          ),
        );
        await catalog.setSetting('example.demo', 'token', 'old-secret');
        final plugin = await catalog.load('example.demo');
        await tester.pumpWidget(
          MaterialApp(
            home: SourceSettingsPage(catalog: catalog, plugin: plugin),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('确认更改'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('old-secret'), findsNothing);
        expect(find.text('已设置'), findsOneWidget);

        await tester.tap(find.byTooltip('编辑'));
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.obscureText, true);
        expect(field.controller!.text, isEmpty);
        await tester.enterText(find.byType(TextField), 'new-secret');
        await tester.tap(find.text('确认'));
        await tester.pumpAndSettle();
        expect(await plugin.settingValue('token'), 'new-secret');
        expect(find.text('new-secret'), findsNothing);

        fixture.action = (host, key) async {
          expect(await host('settings.get', {'key': 'token'}), 'new-secret');
          await host('store.set', {
            'namespace': 'secret',
            'key': 'session',
            'value': 'authenticated',
          });
          return {'message': '登录成功'};
        };
        await tester.tap(find.text('Test plugin'));
        await tester.pumpAndSettle();
        expect(find.text('登录成功'), findsOneWidget);
        expect(find.text('确认更改'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );
}
