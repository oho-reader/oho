import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/app_theme.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets('app bar titles align left on $platform in $brightness', (
        tester,
      ) async {
        final theme = buildAppTheme(
          ColorScheme.fromSeed(seedColor: Colors.pink, brightness: brightness),
        ).copyWith(platform: platform);

        for (final title in ['首页', '分类']) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                appBar: AppBar(
                  title: Text(title),
                  actions: [
                    IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.settings),
                    ),
                  ],
                ),
              ),
            ),
          );
          expect(tester.getTopLeft(find.text(title)).dx, 16);
        }
      });
    }
  }
}
