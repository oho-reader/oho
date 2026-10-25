import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';

void main() {
  testWidgets('Four content tabs follow the default order', (tester) async {
    await tester.pumpWidget(const OhoApp());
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
      expect(find.text('$name页面'), findsOneWidget);
      expect(find.byTooltip('设置'), findsNothing);
    }
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home entries open their corresponding pages', (tester) async {
    await tester.pumpWidget(const OhoApp());

    final entries = [
      (finder: find.byType(TextField), page: '搜索页面'),
      (finder: find.text('历史'), page: '历史页面'),
      (finder: find.text('稍后阅读'), page: '稍后阅读页面'),
      (finder: find.text('下载'), page: '下载页面'),
      (finder: find.text('本地漫画'), page: '阅读器测试'),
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
    expect(find.text('书源页面'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home fits a narrow mobile screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const OhoApp());
    expect(find.byTooltip('设置'), findsOneWidget);
    expect(find.byTooltip('插件'), findsNothing);
    await tester.ensureVisible(find.text('本地漫画'));
    await tester.tap(find.text('本地漫画'));
    await tester.pumpAndSettle();
    expect(find.text('选择 ZIP / CBZ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
