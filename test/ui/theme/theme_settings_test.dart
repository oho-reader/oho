import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/theme.dart';
import 'package:oho/ui/theme/theme_settings_page.dart';

import '../../support/reader_settings.dart';

void main() {
  testWidgets(
    'Theme choices apply throughout the app and follow system brightness',
    (tester) async {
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
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('主题设置'));
      await tester.pumpAndSettle();
      expect(find.byType(ThemeSettingsPage), findsOneWidget);
      expect(
        tester
            .widget<SegmentedButton<ThemeMode>>(
              find.byType(SegmentedButton<ThemeMode>),
            )
            .selected,
        {ThemeMode.system},
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '淡粉色'))
            .selected,
        isTrue,
      );

      ColorScheme scheme() =>
          Theme.of(tester.element(find.byType(ThemeSettingsPage))).colorScheme;
      expect(
        scheme(),
        ColorScheme.fromSeed(seedColor: Color(ThemeColor.pink.seed)),
      );
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(scheme().brightness, Brightness.dark);
      await tester.tap(find.widgetWithText(ChoiceChip, '蓝色'));
      await tester.pumpAndSettle();
      expect(
        scheme(),
        ColorScheme.fromSeed(
          seedColor: Color(ThemeColor.blue.seed),
          brightness: Brightness.dark,
        ),
      );
      await tester.tap(find.text('浅色'));
      await tester.pumpAndSettle();
      expect(scheme().brightness, Brightness.light);
      await tester.tap(find.text('跟随系统'));
      await tester.pumpAndSettle();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(scheme().brightness, Brightness.dark);
      await settings.saved;
      final restored = await ThemeSettingsModel.load();
      addTearDown(restored.dispose);
      expect(restored.mode, ThemeAppearance.system);
      expect(restored.color, ThemeColor.blue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('设置'))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
