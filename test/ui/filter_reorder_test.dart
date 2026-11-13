import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/preferences/comment_filter_preferences.dart';
import 'package:oho/data/preferences/search_filter_preferences.dart';
import 'package:oho/domain/search.dart';
import 'package:oho/ui/settings/comment_filter_settings_page.dart';
import 'package:oho/ui/settings/search_filter_settings_page.dart';

import '../helpers/memory_preferences.dart';
import '../helpers/reorder.dart';

void main() {
  for (final search in [false, true]) {
    testWidgets(
      '${search ? 'search rules' : 'comment keywords'} reorder and persist',
      (tester) async {
        final store = MemoryPreferences();
        final comments = CommentFilterPreferences(store: store);
        final rules = SearchFilterPreferences(store: store);
        for (final word in ['One', 'Two', 'Three']) {
          await comments.add(word);
          await rules.add(SearchFilterRule(keyword: word));
        }
        comments.dispose();
        rules.dispose();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [preferencesStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              home: search
                  ? const SearchFilterSettingsPage()
                  : const CommentFilterSettingsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // A normal swipe must not change ordering or open the edit dialog.
        await tester.drag(find.text('One'), const Offset(0, 150));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.text('One')).dy,
          lessThan(tester.getTopLeft(find.text('Two')).dy),
        );
        expect(find.byType(AlertDialog), findsNothing);
        await holdAndDragRow(tester, find.text('One'), search ? 170 : 120);
        expect(
          tester.getTopLeft(find.text('Two')).dy,
          lessThan(tester.getTopLeft(find.text('One')).dy),
        );
        expect(find.byType(AlertDialog), findsNothing);
        Future<List<String>> savedOrder() async {
          if (search) {
            final restored = await SearchFilterPreferences.load(store);
            final order = restored.rules.map((rule) => rule.keyword).toList();
            restored.dispose();
            return order;
          }
          final restored = await CommentFilterPreferences.load(store);
          final order = restored.keywords;
          restored.dispose();
          return order;
        }

        final order = await savedOrder();
        expect(order.first, 'Two');
        expect(order.indexOf('One'), greaterThan(0));
        // Delete controls remain outside the long-press drag region.
        final delete = find.byTooltip(search ? '删除规则' : '删除关键词').first;
        final gesture = await tester.startGesture(tester.getCenter(delete));
        await tester.pump(const Duration(seconds: 1));
        await gesture.moveBy(const Offset(0, 150));
        await tester.pumpAndSettle();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(await savedOrder(), order);
        if (search) {
          await tester.tap(find.text('Two'));
          await tester.pumpAndSettle();
          expect(find.text('编辑规则'), findsOneWidget);
          await tester.enterText(find.byType(TextFormField), 'Edited');
          await tester.tap(find.text('保存'));
          await tester.pumpAndSettle();
          expect((await savedOrder()).first, 'Edited');
        }
        await tester.tap(delete);
        await tester.pumpAndSettle();
        expect((await savedOrder()).length, 2);
        expect(find.text(search ? '添加规则' : '添加关键词'), findsOneWidget);
      },
    );
  }
}
