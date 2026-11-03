import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/sources/api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/ui/sources/source_settings.dart';
import 'package:oho/ui/sources/sources_page.dart';

import '../../support/source_fixture.dart';
import '../../support/source_secrets.dart';
import '../../support/ui_source.dart';

void main() {
  test('Account declarations validate form references and explicit state', () {
    const field = {
      'key': 'password',
      'type': 'textfield',
      'label': '密码',
      'secret': true,
    };
    const login = {
      'key': 'login',
      'type': 'button',
      'label': '登录',
      'role': 'login',
      'loggedIn': false,
      'form': ['password'],
    };
    const logout = {
      'key': 'logout',
      'type': 'button',
      'label': '注销',
      'role': 'logout',
    };
    validateSourceSettings([field, login, logout]);
    for (final invalid in [
      {...login, 'loggedIn': 'false'},
      {...login}..remove('loggedIn'),
      {
        ...login,
        'form': ['password', 'password'],
      },
      {
        ...login,
        'form': ['missing'],
      },
      {
        ...login,
        'form': ['logout'],
      },
      {...login, 'icon': 'unknown'},
      {...login, 'actionLabel': '执行'},
    ]) {
      expect(
        () => validateSourceSettings([field, invalid, logout]),
        throwsA(isA<SourceException>()),
      );
    }
    expect(
      () => validateSourceSettings([field, logout]),
      throwsA(isA<SourceException>()),
    );
    expect(
      () => validateSourceSettings([
        field,
        login,
        {...login, 'key': 'other'},
      ]),
      throwsA(isA<SourceException>()),
    );
  });

  // Secret editing must neither expose stored credentials nor require a second
  // global confirmation before an authentication action sees the saved value.
  testWidgets(
    'Secret edits save individually and actions use the active session',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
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
          ProviderScope(
            overrides: [sourceCatalogProvider.overrideWithValue(catalog)],
            child: const MaterialApp(home: SourcesPage()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SourceSettings), findsNothing);
        expect(find.byTooltip('拖动排序'), findsOneWidget);
        await tester.tap(find.text('Demo source'));
        await tester.pumpAndSettle();
        expect(find.byType(SourceSettings), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(find.text('确认更改'), findsNothing);
        expect(find.text('执行'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('old-secret'), findsNothing);
        expect(find.text('已设置'), findsOneWidget);

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Alternative').last);
        await tester.pumpAndSettle();
        expect(await plugin.settingValue('cdn'), 'https://cdn.example.org');
        Future<void> waitForSave() async {
          for (var i = 0; i < 100; i++) {
            final enabledEdit = find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton &&
                  widget.tooltip == '编辑' &&
                  widget.onPressed != null,
            );
            if (enabledEdit.evaluate().isNotEmpty) return;
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
          fail('Settings did not finish saving');
        }

        await waitForSave();
        expect(find.byType(LinearProgressIndicator), findsNothing);

        await tester.tap(find.byTooltip('编辑'));
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.obscureText, true);
        expect(field.controller!.text, isEmpty);
        await tester.enterText(find.byType(TextField), 'new-secret');
        await tester.tap(find.text('确认'));
        await tester.pumpAndSettle();
        expect(await plugin.settingValue('token'), 'new-secret');
        await waitForSave();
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

  testWidgets(
    'Transient account form, failure and logout follow source state',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        var loggedIn = false;
        const declarations = <Map<String, Object?>>[
          {'key': 'username', 'type': 'textfield', 'label': '用户名'},
          {
            'key': 'password',
            'type': 'textfield',
            'label': '密码',
            'secret': true,
          },
          {
            'key': 'signin',
            'type': 'button',
            'label': '登录',
            'role': 'login',
            'loggedIn': false,
            'form': ['username', 'password', 'webLogin'],
          },
          {
            'key': 'webLogin',
            'type': 'button',
            'label': '通过 WebView 登录',
            'icon': 'login',
          },
          {
            'key': 'signout',
            'type': 'button',
            'label': '退出登录',
            'role': 'logout',
          },
          {
            'key': 'refresh',
            'type': 'button',
            'label': '刷新域名列表',
            'actionLabel': '刷新',
          },
        ];
        final runtime = UiSourceRuntime();
        runtime.declaration.addAll({
          'methods': [
            ...runtime.description['methods'] as List,
            'getSettings',
            'onAction',
          ],
          'settings': declarations,
        });
        runtime.handlers['getSettings'] = (_) => [
          for (final setting in declarations)
            if (setting['role'] == 'login')
              {...setting, 'loggedIn': loggedIn}
            else
              setting,
        ];
        final harness = await UiSourceHarness.create(runtime: runtime);
        addTearDown(harness.close);
        final catalog = harness.sources;
        final plugin = await catalog.load('example.demo');
        await catalog.applySettings('example.demo', {
          'username': 'saved-user',
          'password': 'old-secret',
        });
        await expectLater(
          catalog.runAction(
            'example.demo',
            'refresh',
            values: {'password': 'bad'},
          ),
          throwsA(isA<SourceException>()),
        );
        await expectLater(
          catalog.runAction(
            'example.demo',
            'signin',
            values: {'unknown': 'bad'},
          ),
          throwsA(isA<SourceException>()),
        );
        runtime.handlers['onAction'] = (args) async {
          if (args['key'] == 'webLogin') {
            expect(args['values'], {'username': '', 'password': ''});
            loggedIn = true;
            return {'message': '网页登录成功'};
          }
          if (args['key'] == 'signout') {
            loggedIn = false;
            return {'message': '已注销'};
          }
          if (args['key'] == 'signin') {
            final values = args['values']! as Map;
            expect(await plugin.settingValue('username'), 'saved-user');
            expect(await plugin.settingValue('password'), 'old-secret');
            if (values['password'] != 'new-secret') {
              throw const SourceException('loginRequired', '密码错误');
            }
            expect(values['username'], 'new-user');
            loggedIn = true;
            return {'message': '登录成功'};
          }
          return null;
        };
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sourceCatalogProvider.overrideWithValue(catalog)],
            child: const MaterialApp(home: SourcesPage()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('example.demo'));
        await tester.pumpAndSettle();
        expect(find.text('用户名'), findsNothing);
        expect(find.text('密码'), findsNothing);
        expect(find.text('执行'), findsNothing);
        expect(find.text('注销'), findsNothing);
        expect(find.text('重新登录'), findsNothing);
        expect(find.byIcon(Icons.login), findsOneWidget);
        expect(find.text('通过 WebView 登录'), findsNothing);
        expect(find.widgetWithText(FilledButton, '刷新'), findsOneWidget);

        await tester.tap(find.text('登录'));
        await tester.pumpAndSettle();
        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(2));
        expect(
          tester.widget<TextField>(fields.at(0)).controller!.text,
          isEmpty,
        );
        final password = tester.widget<TextField>(fields.at(1));
        expect(password.obscureText, isTrue);
        expect(password.controller!.text, isEmpty);
        expect(find.text('old-secret'), findsNothing);
        await tester.enterText(fields.at(0), 'new-user');
        await tester.enterText(fields.at(1), 'bad-secret');
        await tester.tap(find.widgetWithText(FilledButton, '登录'));
        await tester.pumpAndSettle();
        expect(find.textContaining('密码错误'), findsOneWidget);
        expect(fields, findsNWidgets(2));
        expect(loggedIn, isFalse);

        // Retry restores the form; failed attempts never persist its values.
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        await tester.enterText(fields.at(0), 'saved-user');
        await tester.tap(find.widgetWithText(FilledButton, '登录'));
        await tester.pumpAndSettle();
        expect(await plugin.settingValue('username'), 'saved-user');
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        await tester.enterText(fields.at(0), 'new-user');
        await tester.enterText(fields.at(1), 'new-secret');
        await tester.tap(find.widgetWithText(FilledButton, '登录'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(find.text('重新登录'), findsNothing);
        expect(find.text('注销'), findsOneWidget);
        expect(find.byIcon(Icons.login), findsNothing);
        expect(find.byIcon(Icons.logout), findsOneWidget);
        expect(find.text('登录'), findsNothing);
        expect(find.text('new-secret'), findsNothing);

        expect(await plugin.settingValue('username'), 'saved-user');
        expect(await plugin.settingValue('password'), 'old-secret');
        await tester.tap(find.text('注销'));
        await tester.pumpAndSettle();
        expect(loggedIn, isFalse);
        expect(find.text('登录'), findsOneWidget);
        expect(find.text('注销'), findsNothing);
        expect(find.text('重新登录'), findsNothing);
        expect(find.text('用户名'), findsNothing);
        expect(find.text('密码'), findsNothing);
        await tester.tap(find.text('登录'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(fields.at(0)).controller!.text,
          isEmpty,
        );
        expect(
          tester.widget<TextField>(fields.at(1)).controller!.text,
          isEmpty,
        );
        await tester.enterText(fields.at(0), 'discarded-user');
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(await plugin.settingValue('username'), 'saved-user');
        expect(await plugin.settingValue('password'), 'old-secret');
        await tester.tap(find.text('登录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('通过 WebView 登录'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(find.text('注销'), findsOneWidget);
        expect(loggedIn, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    },
  );
}
