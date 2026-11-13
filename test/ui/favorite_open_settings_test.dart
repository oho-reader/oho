import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/preferences/favorite_preferences.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/settings/browsing_settings_page.dart';

import '../helpers/memory_preferences.dart';

void main() {
  testWidgets(
    'browsing settings persist the favorite default and explain long press',
    (tester) async {
      final store = MemoryPreferences();
      store.strings[FavoritePreferences.storageKey] = 'details';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesStoreProvider.overrideWithValue(store)],
          child: const MaterialApp(home: BrowsingSettingsPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('点击收藏项时'));
      expect(find.text('查看详情 · 长按始终显示菜单'), findsOneWidget);
      await tester.tap(find.text('点击收藏项时'));
      await tester.pumpAndSettle();
      for (final label in ['显示菜单', '查看详情', '阅读', '离线阅读']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('离线阅读'));
      await tester.pumpAndSettle();
      expect(store.strings[FavoritePreferences.storageKey], 'offline');
      expect(find.text('离线阅读 · 长按始终显示菜单'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
