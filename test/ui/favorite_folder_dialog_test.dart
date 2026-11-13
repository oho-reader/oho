import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/favorites/favorite_folder_dialogs.dart';

void main() {
  testWidgets('folder save errors do not expose source internals', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FolderNameDialog<void>(
            onSave: (_) async => throw StateError('Long internal source error'),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Folder');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsOneWidget);
    expect(find.textContaining('internal'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Folder',
    );
  });

  testWidgets('folder validation remains actionable without making a request', (
    tester,
  ) async {
    var saves = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FolderNameDialog<void>(
            validate: (name) => name.isEmpty ? '名称不能为空' : null,
            onSave: (_) async {
              saves++;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('名称不能为空'), findsOneWidget);
    expect(saves, 0);
  });
}
