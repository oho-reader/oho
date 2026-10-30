import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/reader/reader.dart';

import 'support/reader_settings.dart';

void main() {
  testWidgets('Four content tabs follow the default order', (tester) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('搜索'), findsOneWidget);
    expect(
      tester
          .widgetList<NavigationDestination>(find.byType(NavigationDestination))
          .map((tab) => tab.label),
      ['首页', '收藏', '探索', '分类'],
    );

    for (final name in ['收藏', '探索', '分类']) {
      await tester.tap(find.widgetWithText(NavigationDestination, name));
      await tester.pumpAndSettle();
      if (name == '探索') {
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(find.byType(TabBar), findsNothing);
      } else {
        expect(find.text(name == '收藏' ? '暂无收藏' : '暂无已启用的漫画源'), findsOneWidget);
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(find.byTooltip('搜索'), findsOneWidget);
      }
    }
    await tester.tap(find.widgetWithText(NavigationDestination, '首页'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('搜索'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Browse refresh is hidden by default and absent from app bars', (
    tester,
  ) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );
    for (final tab in ['探索', '分类']) {
      await tester.tap(find.widgetWithText(NavigationDestination, tab));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byType(RefreshIndicator), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('刷新'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('设置'),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'Home settings is in the app bar and settings entries omit the suffix',
    (tester) async {
      await tester.pumpWidget(
        OhoApp(readerSettings: await createReaderSettings()),
      );
      final action = find.byTooltip('设置');
      expect(
        find.ancestor(of: action, matching: find.byType(AppBar)),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(
        find.ancestor(of: find.byTooltip('搜索'), matching: find.byType(AppBar)),
        findsOneWidget,
      );
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<ListTile>(find.byType(ListTile))
            .map((tile) => (tile.title! as Text).data),
        ['首页', '主题', '下载', '探索', '分类', '搜索', '阅读器', '漫画源'],
      );
      await tester.tap(find.widgetWithText(ListTile, '搜索'));
      await tester.pumpAndSettle();
      expect(find.text('过滤规则'), findsOneWidget);
      expect(find.text('漫画源排序'), findsOneWidget);
      expect(find.text('添加规则'), findsNothing);
      await tester.tap(find.text('过滤规则'));
      await tester.pumpAndSettle();
      expect(find.text('添加规则'), findsOneWidget);
    },
  );

  testWidgets('Category has only one app bar and title', (tester) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '分类'));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.widgetWithText(AppBar, '分类'), findsOneWidget);
  });

  testWidgets('Category settings button opens the settings hub first', (
    tester,
  ) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '分类'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('主题'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '分类'));
    await tester.pumpAndSettle();
    expect(find.text('暂无已启用的漫画源'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
  });

  testWidgets('Home entries open their corresponding pages', (tester) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );

    final entries = [
      (finder: find.byTooltip('搜索'), page: '搜索历史'),
      (finder: find.text('历史'), page: '暂无阅读历史'),
      (finder: find.text('稍后再看'), page: '暂无稍后再看的作品'),
      (finder: find.text('本地'), page: '暂无本地漫画'),
    ];
    for (final entry in entries) {
      await tester.ensureVisible(entry.finder);
      await tester.tap(entry.finder);
      await tester.pumpAndSettle();
      expect(find.text(entry.page), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
    }

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '分类'));
    await tester.pumpAndSettle();
    expect(find.text('暂无已启用的漫画源'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('漫画源'));
    await tester.pumpAndSettle();
    expect(find.text('漫画源尚未初始化'), findsOneWidget);
    expect(find.byTooltip('导入 .js'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('搜索'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Global reader settings are accessible without opening a comic', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = await createReaderSettings();
    await tester.pumpWidget(OhoApp(readerSettings: settings));
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '阅读器'));
    await tester.pumpAndSettle();
    expect(find.textContaining('设置对所有漫画生效'), findsNothing);
    final modeButton = find.byType(DropdownButton<ReadingMode>);
    final modeRect = tester.getRect(modeButton);
    expect(modeRect.right, 304);
    expect(modeRect.width, lessThan(144));
    expect(modeRect.center.dy, tester.getRect(find.text('阅读模式')).center.dy);
    expect(
      tester.widget<DropdownButton<ReadingMode>>(modeButton).isExpanded,
      isFalse,
    );
    await tester.tap(modeButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('从右到左').last);
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 0);
    expect(slider.max, 10);
    expect(slider.divisions, 10);
    slider.onChanged!(7);
    await tester.pumpAndSettle();
    expect(settings.settings.mode, ReadingMode.rightToLeft);
    expect(settings.settings.preloadPages, 7);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '阅读器'));
    await tester.pumpAndSettle();
    expect(find.text('从右到左'), findsOneWidget);
    expect(find.text('7 页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home fits a narrow mobile screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );
    expect(find.byTooltip('设置'), findsOneWidget);
    expect(find.byTooltip('插件'), findsNothing);
    expect(find.text('下载'), findsNothing);
    await tester.ensureVisible(find.text('本地'));
    await tester.tap(find.text('本地'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('导入漫画'), findsOneWidget);
    expect(find.text('暂无本地漫画'), findsOneWidget);
    expect(find.widgetWithText(AppBar, '本地'), findsOneWidget);
    final downloads = find.byTooltip('下载');
    expect(
      find.ancestor(of: downloads, matching: find.byType(AppBar)),
      findsOneWidget,
    );
    await tester.tap(downloads);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '下载'), findsOneWidget);
    expect(find.text('下载尚未初始化'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '本地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
