import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/preferences/favorite_preferences.dart';
import 'package:oho/data/preferences/following_preferences.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/settings/browsing_settings_page.dart';

import '../helpers/memory_preferences.dart';

void main() {
  testWidgets(
    'browsing settings persist favorite open action and following auto check',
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
      expect(find.text('搜索过滤'), findsOneWidget);
      expect(find.text('评论过滤'), findsOneWidget);
      await tester.ensureVisible(find.text('点击收藏项时'));
      expect(
        find.byType(DropdownButtonFormField<FavoriteOpenAction>),
        findsOneWidget,
      );
      expect(find.text('查看详情'), findsOneWidget);
      await tester.tap(
        find.byType(DropdownButtonFormField<FavoriteOpenAction>),
      );
      await tester.pumpAndSettle();
      for (final label in ['显示菜单', '查看详情', '阅读', '离线阅读']) {
        expect(find.text(label), findsWidgets);
      }
      await tester.tap(find.text('离线阅读').last);
      await tester.pumpAndSettle();
      expect(store.strings[FavoritePreferences.storageKey], 'offline');
      expect(find.text('离线阅读'), findsOneWidget);

      final autoCheck = find.widgetWithText(SwitchListTile, '追更自动检查');
      expect(tester.widget<SwitchListTile>(autoCheck).value, isFalse);
      await tester.tap(autoCheck);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(autoCheck).value, isTrue);
      expect(store.bools[FollowingPreferences.enabledKey], isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
