import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/ui/sources/source_login_page.dart';
import 'package:oho/ui/sources/source_settings.dart';

const _settings = <Map<String, Object?>>[
  {'key': 'username', 'type': 'textfield', 'label': 'Username'},
  {'key': 'password', 'type': 'textfield', 'label': 'Password', 'secret': true},
];

class _Instance implements SourceInstance {
  @override
  Future<Object?> settingValue(String key) async => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources implements SourceRepository {
  @override
  Future<SourceInstance> load(String id) async => _Instance();

  @override
  Future<List<Map<String, Object?>>> settings(String id) async => _settings;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> checkVisibilityToggle(WidgetTester tester, Finder field) async {
  await tester.enterText(field, 'my-password');
  final controller = tester.widget<TextField>(field).controller!;
  final selection = controller.selection;
  expect(tester.widget<TextField>(field).obscureText, isTrue);

  await tester.tap(find.byTooltip('显示密码'));
  await tester.pumpAndSettle();
  expect(tester.widget<TextField>(field).obscureText, isFalse);
  expect(controller.text, 'my-password');
  expect(controller.selection, selection);

  await tester.tap(find.byTooltip('隐藏密码'));
  await tester.pumpAndSettle();
  expect(tester.widget<TextField>(field).obscureText, isTrue);
  expect(controller.text, 'my-password');
}

void main() {
  testWidgets(
    'login passwords can be revealed and hidden without losing input',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SourceLoginPage(
            catalog: _Sources(),
            sourceId: 'test',
            login: const {
              'key': 'login',
              'label': 'Sign in',
              'form': ['username', 'password'],
            },
            settings: _settings,
          ),
        ),
      );
      expect(find.byTooltip('显示密码'), findsOneWidget);
      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.first).obscureText, isFalse);
      await checkVisibilityToggle(tester, fields.last);
    },
  );

  testWidgets('secret setting dialogs reset visibility when reopened', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SourceSettings(catalog: _Sources(), sourceId: 'test'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('编辑').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('显示密码'), findsNothing);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('编辑').last);
    await tester.pumpAndSettle();
    await checkVisibilityToggle(tester, find.byType(TextField));
    await tester.tap(find.byTooltip('显示密码'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('编辑').last);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.obscureText, isTrue);
    expect(field.controller!.text, isEmpty);
  });
}
