import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/favorites/view_settings.dart';
import 'package:oho/services/favorites/network_favorites.dart';
import 'package:oho/ui/favorites/favorite_management.dart';

void main() {
  FavoriteViewSettings? result;

  Future<void> open(
    WidgetTester tester, {
    FavoriteViewSettings settings = const FavoriteViewSettings(),
    NetworkFavoriteFolder? remote,
    bool allowCustom = true,
    double textScale = 1,
  }) async {
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                result = await showFavoriteFilters(
                  context,
                  settings,
                  remote: remote,
                  allowCustom: allowCustom,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> toggleState(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(CheckboxMenuButton, label));
    await tester.pumpAndSettle();
  }

  Future<void> closeStates(WidgetTester tester) async {
    await tester.tap(find.text('阅读状态'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Centered dialog offers the six combined sort options without an ascending switch',
    (tester) async {
      await open(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      final field = tester.widget<DropdownButtonFormField<FavoriteSort>>(
        find.byType(DropdownButtonFormField<FavoriteSort>),
      );
      expect(field.initialValue, FavoriteSort.custom);
      await tester.tap(find.byType(DropdownButtonFormField<FavoriteSort>));
      await tester.pumpAndSettle();
      for (final label in ['自定义', '名称升序', '名称降序', '最新优先', '最早优先', '作者']) {
        expect(find.text(label).hitTestable(), findsWidgets);
      }
      expect(find.text('默认'), findsNothing);
      await tester.tap(find.text('名称降序').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(result?.sort, FavoriteSort.titleDescending);
    },
  );

  testWidgets(
    'Reading dropdown toggles multiple states without closing and allows selecting none',
    (tester) async {
      await open(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, '全部'));
      await tester.pumpAndSettle();
      await toggleState(tester, '读完');
      await toggleState(tester, '未读完');
      expect(find.byType(CheckboxMenuButton), findsNWidgets(3));
      expect(
        tester
            .widget<CheckboxMenuButton>(
              find.widgetWithText(CheckboxMenuButton, '没读'),
            )
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<CheckboxMenuButton>(
              find.widgetWithText(CheckboxMenuButton, '读完'),
            )
            .value,
        isFalse,
      );
      await toggleState(tester, '读完');
      await closeStates(tester);
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(result?.states, {
        FavoriteReadState.completed,
        FavoriteReadState.unread,
      });

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, '全部'));
      await tester.pumpAndSettle();
      for (final state in FavoriteReadState.values) {
        await toggleState(tester, state.label);
      }
      await closeStates(tester);
      expect(find.widgetWithText(OutlinedButton, '未选择'), findsOneWidget);
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(result?.states, isEmpty);
    },
  );

  testWidgets('Cancel discards changes to sorting and reading states', (
    tester,
  ) async {
    const settings = FavoriteViewSettings();
    await open(tester, settings: settings);
    await tester.tap(find.widgetWithText(OutlinedButton, '全部'));
    await tester.pumpAndSettle();
    await toggleState(tester, '没读');
    await closeStates(tester);
    await tester.tap(find.byType(DropdownButtonFormField<FavoriteSort>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('作者').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(settings.states, FavoriteReadState.values.toSet());
    expect(settings.sort, FavoriteSort.custom);
  });

  testWidgets(
    'All local favorites default to custom without requiring manual reorder support',
    (tester) async {
      await open(tester, allowCustom: false);
      final field = tester.widget<DropdownButtonFormField<FavoriteSort>>(
        find.byType(DropdownButtonFormField<FavoriteSort>),
      );
      expect(field.initialValue, FavoriteSort.custom);
      await tester.tap(find.byType(DropdownButtonFormField<FavoriteSort>));
      await tester.pumpAndSettle();
      expect(find.text('自定义').hitTestable(), findsWidgets);
      expect(find.text('作者').hitTestable(), findsOneWidget);
      await tester.tap(find.text('自定义').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(result?.sort, FavoriteSort.custom);
    },
  );

  testWidgets(
    'Network sorting contains only website options and supported custom order',
    (tester) async {
      final remote = NetworkFavoriteFolder({
        'id': 'remote',
        'name': 'Remote',
        'capabilities': ['reorder'],
        'sorts': [
          {'value': 'title:asc', 'label': '网站名称升序'},
        ],
      });
      await open(tester, remote: remote);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('自定义').hitTestable(), findsOneWidget);
      expect(find.text('网站默认').hitTestable(), findsWidgets);
      expect(find.text('作者'), findsNothing);
      expect(find.text('最新优先'), findsNothing);
      await tester.tap(find.text('网站名称升序').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(result?.remoteSort, 'title:asc');
    },
  );

  testWidgets(
    'Network folders with no sorting capability only offer reading states',
    (tester) async {
      await open(
        tester,
        remote: NetworkFavoriteFolder({'id': 'remote', 'name': 'Remote'}),
        allowCustom: false,
      );
      expect(find.text('阅读状态'), findsOneWidget);
      expect(find.text('排序方式'), findsNothing);
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    },
  );

  testWidgets('Filter dialog and menus fit narrow screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, textScale: 1.5);
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(OutlinedButton, '全部'));
    await tester.pumpAndSettle();
    await toggleState(tester, '没读');
    await closeStates(tester);
    await tester.tap(find.byType(DropdownButtonFormField<FavoriteSort>));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('作者').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(result?.sort, FavoriteSort.author);
    expect(result?.states, {
      FavoriteReadState.completed,
      FavoriteReadState.unfinished,
    });
    expect(tester.takeException(), isNull);
  });
}
