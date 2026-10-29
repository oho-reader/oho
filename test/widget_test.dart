import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/reader.dart';

import 'support/reader_settings.dart';

void main() {
  testWidgets('Four content tabs follow the default order', (tester) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester
          .widgetList<NavigationDestination>(find.byType(NavigationDestination))
          .map((tab) => tab.label),
      ['Home', 'Favorites', 'Explore', 'Category'],
    );

    for (final name in ['Favorites', 'Explore', 'Category']) {
      await tester.tap(find.widgetWithText(NavigationDestination, name));
      await tester.pumpAndSettle();
      if (name == 'Explore') {
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(find.byType(TabBar), findsNothing);
      } else {
        expect(
          find.text(name == 'Favorites' ? '暂无收藏' : '暂无已启用的书源，请先导入并启用书源'),
          findsOneWidget,
        );
        expect(find.byTooltip('设置'), findsNothing);
      }
    }
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home entries open their corresponding pages', (tester) async {
    await tester.pumpWidget(
      OhoApp(readerSettings: await createReaderSettings()),
    );

    final entries = [
      (finder: find.byType(TextField), page: '暂无搜索记录'),
      (finder: find.text('历史'), page: '暂无阅读历史'),
      (finder: find.text('稍后再看'), page: '暂无稍后再看的作品'),
      (finder: find.text('下载'), page: '下载尚未初始化'),
      (finder: find.text('本地漫画'), page: '暂无本地漫画'),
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
    await tester.tap(find.text('书源'));
    await tester.pumpAndSettle();
    expect(find.text('书源尚未初始化'), findsOneWidget);
    expect(find.byTooltip('导入 .js'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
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
    await tester.tap(find.text('阅读器设置'));
    await tester.pumpAndSettle();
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
    await tester.tap(find.text('阅读器设置'));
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
    await tester.ensureVisible(find.text('本地漫画'));
    await tester.tap(find.text('本地漫画'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('导入漫画'), findsOneWidget);
    expect(find.text('暂无本地漫画'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
