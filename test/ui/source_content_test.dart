import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/ui/explore/explore_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/shared/comic_tags.dart';

import '../support/ui_source.dart';

Widget app(UiSourceHarness harness, Widget home) => ProviderScope(
  overrides: [
    sourceCatalogProvider.overrideWithValue(harness.sources),
    preferencesRepositoryProvider.overrideWithValue(harness.preferences),
  ],
  child: MaterialApp(home: home),
);

void main() {
  // Async declarations must not be replaced by static defaults or reloaded for
  // every pagination request, and getHome must never trigger getList itself.
  testWidgets(
    'Dynamic home more loads target filters; pagination retains snapshot, refresh reloads',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create();
        addTearDown(h.close);
        await tester.pumpWidget(app(h, ExplorePage(onOpenSettings: () {})));
        await tester.pumpAndSettle();
        expect(find.text('动态推荐'), findsOneWidget);
        expect(find.text('最近更新'), findsOneWidget);
        expect(h.runtime.calls.where((c) => c.$1 == 'getList'), isEmpty);
        await tester.tap(find.text('更多'));
        await tester.pumpAndSettle();
        expect(find.text('漫画列表1'), findsOneWidget);
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['target'],
          {'kind': 'weekly'},
        );
        await tester.tap(find.byTooltip('筛选与排序'));
        await tester.pumpAndSettle();
        expect(find.text('第1期'), findsOneWidget);
        expect(find.text('类型'), findsOneWidget);
        await tester.tap(find.text('下一期'));
        await tester.tap(find.text('韩漫'));
        await tester.tap(find.text('应用'));
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['filters'],
          {'period': 'next', 'type': 'korea'},
        );
        final declarations = h.runtime.calls
            .where((c) => c.$1 == 'getListFilters')
            .length;
        await tester.tap(find.text('下一页'));
        await tester.pumpAndSettle();
        expect(find.text('漫画列表2'), findsOneWidget);
        expect(
          h.runtime.calls.where((c) => c.$1 == 'getListFilters').length,
          declarations,
        );
        await tester.tap(find.byTooltip('筛选与排序'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('第1期'));
        await tester.tap(find.text('应用'));
        await tester.pumpAndSettle();
        h.runtime.period = '2';
        await tester.tap(find.byTooltip('刷新'));
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getList').$2['filters'],
          {'period': '2', 'type': 'korea'},
        );
        await tester.tap(find.byTooltip('筛选与排序'));
        await tester.pumpAndSettle();
        expect(find.text('第2期'), findsOneWidget);
        expect(find.text('第1期'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

  testWidgets(
    'Sources without home keep explore pagination, including page two',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create(home: false);
        addTearDown(h.close);
        await tester.pumpWidget(app(h, ExplorePage(onOpenSettings: () {})));
        await tester.pumpAndSettle();
        expect(find.text('漫画列表1'), findsOneWidget);
        await tester.tap(find.text('下一页'));
        await tester.pumpAndSettle();
        expect(find.text('漫画列表2'), findsOneWidget);
        expect(h.runtime.calls.where((c) => c.$1 == 'getHome'), isEmpty);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

  testWidgets(
    'Detail metadata and related navigation connect to top comments with retry and timeText',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create();
        addTearDown(h.close);
        var fail = true;
        h.runtime.handlers['getComments'] = (args) {
          if (args['page'] == 2 && fail) {
            throw const SourceException('requestFailed', '临时失败');
          }
          return {
            'items': [
              {
                'id': '${args['page']}',
                'author': '读者',
                'content': '<b>评论${args['page']}</b>',
                'timeText': '昨天 12:30',
              },
            ],
            'totalPages': 3,
          };
        };
        await tester.pumpWidget(
          app(
            h,
            const ComicDetailPage(
              summary: ComicSummary(
                sourceId: 'example.demo',
                id: '1',
                title: '漫画1',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('浏览'), findsOneWidget);
        expect(find.text('20'), findsOneWidget);
        expect(find.text('点赞'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        for (final label in ['2026-10-31', '20', '3']) {
          final pill = tester.widget<TagPill>(
            find.byWidgetPredicate(
              (widget) => widget is TagPill && widget.text == label,
            ),
          );
          expect(pill.onPressed, isNull);
        }
        expect(find.text('浏览：20'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('相关推荐'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('相关推荐'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('漫画推荐详情'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('漫画推荐详情'));
        await tester.pumpAndSettle();
        expect(find.byType(ComicDetailPage), findsOneWidget);
        expect(
          h.runtime.calls.lastWhere((c) => c.$1 == 'getComic').$2['comicId'],
          '推荐详情',
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, 250),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('评论'));
        await tester.pumpAndSettle();
        expect(h.runtime.calls.where((c) => c.$1 == 'getComments'), isEmpty);
        await tester.tap(find.text('评论'));
        await tester.pumpAndSettle();
        expect(find.text('昨天 12:30'), findsOneWidget);
        expect(find.text('<b>评论1</b>'), findsOneWidget);
        expect(find.text('发送'), findsNothing);
        expect(find.text('回复'), findsNothing);
        // A short first page automatically requests page two to fill the view.
        expect(find.textContaining('评论加载失败'), findsOneWidget);
        expect(find.text('<b>评论1</b>'), findsOneWidget);
        fail = false;
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(find.text('<b>评论1</b>'), findsOneWidget);
        expect(find.text('<b>评论2</b>'), findsOneWidget);
        expect(find.text('<b>评论3</b>'), findsOneWidget);
        expect(find.text('下一页'), findsNothing);
        expect(find.text('没有更多评论了'), findsOneWidget);
        expect(
          h.runtime.calls
              .where((c) => c.$1 == 'getComments')
              .map((c) => c.$2['page']),
          [1, 2, 2, 3],
        );
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
}
