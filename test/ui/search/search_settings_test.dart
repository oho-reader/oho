import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/search/search_settings.dart';
import 'package:oho/ui/search/search_settings_page.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets(
    'Rules can be validated, added, edited, cancelled and deleted without a source',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: SearchSettingsPage())),
      );
      await tester.pumpAndSettle();
      expect(find.text('添加规则'), findsNothing);
      expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .every((tile) => tile.subtitle == null),
        isTrue,
      );
      await tester.tap(find.text('漫画源排序'));
      await tester.pumpAndSettle();
      expect(find.text('暂无可搜索的漫画源'), findsOneWidget);
      expect(find.text('添加规则'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('过滤规则'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加规则'));
      await tester.pumpAndSettle();
      expect(find.text('标题和标签'), findsOneWidget);
      expect(find.text('包含'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '   ');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('请输入关键词'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '  Alice  ');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('标题和标签 · 包含'), findsOneWidget);
      await tester.tap(find.text('Alice'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<SearchFilterScope>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标签（含作者）').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<SearchFilterMatch>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完全相同').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('标签（含作者） · 完全相同'), findsOneWidget);
      await tester.tap(find.text('Alice'));
      await tester.pumpAndSettle();
      expect(find.text('标签（含作者）'), findsOneWidget);
      expect(find.text('完全相同'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Bob');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('Bob'), findsNothing);
      await tester.tap(find.byTooltip('删除规则'));
      await tester.pumpAndSettle();
      expect(find.text('Alice'), findsNothing);
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).last),
      ).read(searchSettingsModelProvider).value!;
      await settings.saved;
      final restored = await SearchSettingsModel.load();
      expect(restored.rules, isEmpty);
      restored.dispose();
      expect(tester.takeException(), isNull);
    },
  );
}
