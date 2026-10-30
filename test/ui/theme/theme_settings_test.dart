import 'package:dynamic_color/test_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/theme/theme.dart';
import 'package:oho/ui/theme/theme_settings_page.dart';

import '../../support/reader_settings.dart';

void main() {
  setUp(() => DynamicColorTestingUtils.setMockDynamicColors());

  Future<ThemeSettingsModel> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final reader = await createReaderSettings();
    final settings = await ThemeSettingsModel.load();
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      OhoApp(readerSettings: reader, themeSettings: settings),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '主题'));
    await tester.pumpAndSettle();
    expect(find.byType(ThemeSettingsPage), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('主题颜色'), findsOneWidget);
    expect(find.text('自定义'), findsNothing);
    expect(find.byType(Slider), findsNothing);
    return settings;
  }

  void expectThemedTopBar(WidgetTester tester) {
    final appBar = find.byType(AppBar);
    expect(appBar, findsOneWidget);
    final theme = Theme.of(tester.element(appBar));
    expect(
      theme.appBarTheme.backgroundColor,
      theme.colorScheme.surfaceContainer,
    );
    expect(theme.appBarTheme.foregroundColor, theme.colorScheme.onSurface);
    expect(theme.appBarTheme.scrolledUnderElevation, 0);
    expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
    final material = tester.widget<Material>(
      find.descendant(of: appBar, matching: find.byType(Material)).first,
    );
    expect(material.color, theme.colorScheme.surfaceContainer);
    expect(material.surfaceTintColor, Colors.transparent);
  }

  ColorScheme scheme(WidgetTester tester) {
    expectThemedTopBar(tester);
    return Theme.of(tester.element(find.byType(ThemeSettingsPage))).colorScheme;
  }

  testWidgets('Main tabs and secondary pages share the themed top bar', (
    tester,
  ) async {
    final settings = await openSettings(tester);
    for (final mode in [ThemeAppearance.light, ThemeAppearance.dark]) {
      await settings.setMode(mode);
      await tester.pumpAndSettle();
      expectThemedTopBar(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expectThemedTopBar(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expectThemedTopBar(tester);
      for (final tab in ['收藏', '探索', '分类', '首页']) {
        await tester.tap(find.widgetWithText(NavigationDestination, tab));
        await tester.pumpAndSettle();
        expectThemedTopBar(tester);
      }
      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();
      expectThemedTopBar(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, '主题'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Pastel pink is selected by default and appearance choices persist',
    (tester) async {
      final settings = await openSettings(tester);
      expect(
        tester
            .widget<SegmentedButton<ThemeMode>>(
              find.byType(SegmentedButton<ThemeMode>),
            )
            .selected,
        {ThemeMode.system},
      );
      expect(settings.palette, ThemePalette.pink);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey(ThemePalette.pink)),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(
        scheme(tester),
        ColorScheme.fromSeed(seedColor: const Color(0xFFF4B8C8)),
      );
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(
        scheme(tester),
        ColorScheme.fromSeed(
          seedColor: const Color(0xFFF4B8C8),
          brightness: Brightness.dark,
        ),
      );
      await tester.tap(find.text('浅色'));
      await tester.pumpAndSettle();
      expect(scheme(tester).brightness, Brightness.light);
      await tester.tap(find.text('跟随系统'));
      await tester.pumpAndSettle();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(scheme(tester).brightness, Brightness.dark);
      await settings.saved;
      final restored = await ThemeSettingsModel.load();
      addTearDown(restored.dispose);
      expect(restored.mode, ThemeAppearance.system);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('设置'))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Preset cards apply, persist and support narrow screens', (
    tester,
  ) async {
    final settings = await openSettings(tester);
    final blue = find.byKey(const ValueKey(ThemePalette.blue));
    await tester.ensureVisible(blue);
    await tester.pumpAndSettle();
    await tester.tap(blue);
    await tester.pumpAndSettle();
    expect(settings.palette, ThemePalette.blue);
    expect(
      scheme(tester),
      ColorScheme.fromSeed(seedColor: Color(ThemePalette.blue.seed!)),
    );
    expect(
      find.descendant(of: blue, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    await settings.saved;
    final restored = await ThemeSettingsModel.load();
    addTearDown(restored.dispose);
    expect(restored.palette, ThemePalette.blue);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(
      scheme(tester),
      ColorScheme.fromSeed(
        seedColor: Color(ThemePalette.blue.seed!),
        brightness: Brightness.dark,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('System dynamic falls back to pink when unavailable', (
    tester,
  ) async {
    await openSettings(tester);
    await tester.tap(find.byKey(const ValueKey(ThemePalette.dynamicColors)));
    await tester.pumpAndSettle();
    expect(
      scheme(tester),
      ColorScheme.fromSeed(seedColor: const Color(0xFFF4B8C8)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Selecting system dynamic uses the system accent for both modes',
    (tester) async {
      const accent = Color(0xFF008577);
      DynamicColorTestingUtils.setMockDynamicColors(accentColor: accent);
      final settings = await openSettings(tester);
      expect(
        scheme(tester),
        ColorScheme.fromSeed(seedColor: const Color(0xFFF4B8C8)),
      );
      await tester.tap(find.byKey(const ValueKey(ThemePalette.dynamicColors)));
      await tester.pumpAndSettle();
      expect(settings.palette, ThemePalette.dynamicColors);
      expect(scheme(tester), ColorScheme.fromSeed(seedColor: accent));
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(
        scheme(tester),
        ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark),
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('设置'))).colorScheme,
        ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
