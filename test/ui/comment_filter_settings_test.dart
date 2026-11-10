import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/preferences/comment_filters.dart';
import 'package:oho/ui/settings/browsing.dart';

import '../helpers/memory_preferences.dart';

void main() {
  testWidgets(
    'opens comment settings and persists keyword additions and deletions',
    (tester) async {
      final store = MemoryPreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesStoreProvider.overrideWithValue(store)],
          child: const MaterialApp(home: BrowsingSettingsPage()),
        ),
      );
      await tester.tap(find.text('评论过滤'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加关键词'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), ' Spoiler ');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('Spoiler'), findsOneWidget);
      final restored = await CommentFilterPreferences.load(store);
      expect(restored.keywords, ['Spoiler']);
      restored.dispose();
      await tester.tap(find.byTooltip('删除关键词'));
      await tester.pumpAndSettle();
      expect(find.text('Spoiler'), findsNothing);
      final empty = await CommentFilterPreferences.load(store);
      expect(empty.keywords, isEmpty);
      empty.dispose();
    },
  );
}
