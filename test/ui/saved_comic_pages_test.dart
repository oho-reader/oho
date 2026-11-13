import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/history/history_page.dart';
import 'package:oho/ui/read_later/read_later_page.dart';

void main() {
  for (final history in [true, false]) {
    group(history ? 'History page' : 'Read later page', () {
      late StreamController<List<ComicSummary>> comics;
      late ProviderContainer container;
      late List<ComicIdentity> deleted;
      var subscriptions = 0;
      const comic = ComicSummary(sourceId: 'local', id: 'one', title: 'First');

      setUp(() {
        subscriptions = 0;
        comics = StreamController<List<ComicSummary>>.broadcast();
        deleted = [];
        container = ProviderContainer(
          overrides: [
            comicRepositoryProvider.overrideWithValue(ComicRepository()),
            sourceNamesProvider.overrideWithValue({
              'local': 'Local',
              'site': 'Installed site',
            }),
            readingContentProvider.overrideWith(
              (ref) async => ComicRepository(),
            ),
            historyEntriesProvider.overrideWith((ref) {
              if (!history) return Stream.value(const []);
              subscriptions++;
              return comics.stream.map(
                (items) => [
                  for (final item in items)
                    HistoryEntry(
                      identity: item.identity,
                      chapterId: 'chapter',
                      chapterNumber: 2,
                      hasMultipleChapters: true,
                      title: 'Chapter',
                      snapshot: item,
                      pageCount: 10,
                      position: const ReadingPosition(pageIndex: 3),
                      lastReadAt: DateTime(2026),
                    ),
                ],
              );
            }),
            readLaterEntriesProvider.overrideWith((ref) {
              subscriptions++;
              return comics.stream;
            }),
            comicAnnotationsProvider.overrideWithValue(
              ComicAnnotations(
                favorites: const FavoritesSnapshot(),
                history: const [],
                loading: false,
              ),
            ),
            deleteHistoryEntriesProvider.overrideWithValue((identities) async {
              deleted = identities.toList();
            }),
            deleteReadLaterEntriesProvider.overrideWithValue((
              identities,
            ) async {
              deleted = identities.toList();
            }),
          ],
        );
        addTearDown(comics.close);
        addTearDown(container.dispose);
      });

      Future<void> mount(WidgetTester tester) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: history ? const HistoryPage() : const ReadLaterPage(),
            ),
          ),
        );
        await tester.pump();
      }

      testWidgets('shows loading then reacts to list changes', (tester) async {
        await mount(tester);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        comics.add([comic]);
        await tester.pumpAndSettle();
        expect(find.text('First'), findsOneWidget);
        expect(find.text('Local'), findsOneWidget);
        if (history) {
          expect(find.text('第 2 章 - 第 4 页'), findsOneWidget);
        }
        comics.add([
          const ComicSummary(sourceId: 'local', id: 'two', title: 'Second'),
        ]);
        await tester.pumpAndSettle();
        expect(find.text('First'), findsNothing);
        expect(find.text('Second'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'shows source names and falls back to unavailable source IDs',
        (tester) async {
          await mount(tester);
          comics.add([
            const ComicSummary(sourceId: 'site', id: 'one', title: 'Installed'),
            const ComicSummary(
              sourceId: 'missing',
              id: 'two',
              title: 'Unavailable',
            ),
          ]);
          await tester.pumpAndSettle();
          expect(find.text('Installed site'), findsOneWidget);
          expect(find.text('missing'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('shows an error and retries the subscription', (
        tester,
      ) async {
        await mount(tester);
        comics.addError(StateError('Unavailable'));
        await tester.pumpAndSettle();
        expect(find.text(history ? '无法加载历史' : '无法加载稍后再看'), findsOneWidget);
        expect(find.textContaining('Unavailable'), findsNothing);
        await tester.tap(find.text('重试'));
        await tester.pump();
        await tester.pump();
        expect(subscriptions, 2);
        comics.add([comic]);
        await tester.pumpAndSettle();
        expect(find.text('First'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('long press opens a menu and deletes only that record', (
        tester,
      ) async {
        await mount(tester);
        comics.add([
          comic,
          const ComicSummary(sourceId: 'local', id: 'two', title: 'Second'),
        ]);
        await tester.pumpAndSettle();
        expect(find.byTooltip('多选'), findsOneWidget);
        await tester.longPress(find.text('First'));
        await tester.pumpAndSettle();
        expect(find.text('已选 1'), findsNothing);
        expect(find.text(history ? '继续阅读' : '查看详情'), findsOneWidget);
        expect(find.text('刷新信息'), findsNothing);
        await tester.tap(find.text(history ? '删除历史' : '移出稍后再看'));
        await tester.pumpAndSettle();
        expect(deleted, isEmpty);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(deleted, isEmpty);
        await tester.longPress(find.text('First'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(history ? '删除历史' : '移出稍后再看'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('删除'),
          ),
        );
        await tester.pumpAndSettle();
        expect(deleted.map((identity) => identity.key), [comic.identity.key]);
        expect(tester.takeException(), isNull);
      });

      testWidgets('online context menu offers details and refresh', (
        tester,
      ) async {
        await mount(tester);
        comics.add([
          const ComicSummary(sourceId: 'site', id: 'one', title: 'Online'),
        ]);
        await tester.pumpAndSettle();
        await tester.longPress(find.text('Online'));
        await tester.pumpAndSettle();
        expect(find.text('查看详情'), findsOneWidget);
        expect(find.text('刷新信息'), findsOneWidget);
        if (history) expect(find.text('继续阅读'), findsOneWidget);
        expect(find.text('已选 1'), findsNothing);
      });

      testWidgets('deletes only the selected identity after confirmation', (
        tester,
      ) async {
        await mount(tester);
        comics.add([
          comic,
          const ComicSummary(sourceId: 'local', id: 'two', title: 'Second'),
        ]);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('多选'));
        await tester.pumpAndSettle();
        await tester.longPress(find.byKey(ValueKey(comic.identity.key)));
        await tester.pumpAndSettle();
        expect(find.text('已选 1'), findsOneWidget);
        await tester.tap(find.byKey(ValueKey(comic.identity.key)));
        await tester.pumpAndSettle();
        expect(find.text('已选 0'), findsOneWidget);
        await tester.tap(find.byKey(ValueKey(comic.identity.key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除'));
        await tester.pumpAndSettle();
        expect(deleted, isEmpty);
        expect(find.text(history ? '删除 1 条历史？' : '移除 1 部作品？'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('删除'),
          ),
        );
        await tester.pumpAndSettle();
        expect(deleted.map((identity) => identity.key), [comic.identity.key]);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
