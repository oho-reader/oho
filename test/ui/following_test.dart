import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/comics/comic_list.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/domain/following.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/following/following_page.dart';
import 'package:oho/ui/home/home_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

class _Following implements FollowingRepository {
  final entries = <String, FollowingEntry>{};
  final changes = StreamController<List<FollowingEntry>>.broadcast();
  List<FollowingEntry> get current => entries.values.toList()
    ..sort((a, b) => (b.hasUpdates ? 1 : 0).compareTo(a.hasUpdates ? 1 : 0));
  void changed() => changes.add(current);
  @override
  Stream<List<FollowingEntry>> watch() async* {
    yield current;
    yield* changes.stream;
  }

  @override
  Future<void> add(ComicSummary comic, List<ChapterInfo> chapters) async {
    entries[comic.identity.key] = FollowingEntry(
      comic: comic,
      addedAt: 0,
      known: chapters.map((c) => c.id).toSet(),
    );
    changed();
  }

  @override
  Future<void> delete(ComicIdentity comic) async {
    entries.remove(comic.key);
    changed();
  }

  @override
  Future<void> observe(ComicSummary comic, List<ChapterInfo> chapters) async {
    final current = entries[comic.identity.key];
    if (current != null) {
      entries[comic.identity.key] = current.observe(comic, chapters);
    }
    changed();
  }

  @override
  Future<void> opened(ComicIdentity comic, String chapterId) async {
    final current = entries[comic.key];
    if (current != null) entries[comic.key] = current.open(chapterId);
    changed();
  }
}

class _Favorites implements FavoritesRepository {
  final added = <FavoriteItem>[];
  @override
  Stream<FavoritesSnapshot> watch() =>
      Stream.value(const FavoritesSnapshot(lists: [(id: 1, name: 'Saved')]));
  @override
  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) async {
    expect(listIds, {1});
    added.addAll(items);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Preferences implements PreferencesStore {
  bool enabled = false;
  @override
  Future<bool?> getBool(String key) async => enabled;
  @override
  Future<String?> getString(String key) async => null;
  @override
  Future<void> setBool(String key, bool value) async {
    enabled = value;
  }

  @override
  Future<void> setString(String key, String value) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings(preloadPages: 0);
}

class _Chapter implements ChapterContent {
  @override
  String get title => 'New';
  @override
  int get pageCount => 10;
  @override
  Future<Uint8List> readPage(int index) async => throw StateError('No image');
}

const comic = ComicSummary(
  sourceId: 'source',
  id: 'comic',
  title: 'Following comic',
);
const old = ChapterInfo(id: 'old', title: 'Old', order: 0);
const added = ChapterInfo(id: 'new', title: 'New', order: 1);

class _Comics extends ComicRepository {
  _Comics(FollowingRepository following) : super(following: following);
  int calls = 0;
  bool fail = false;
  List<ChapterInfo> chapters = [old];
  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async {
    calls++;
    if (fail) throw StateError('Offline');
    await following!.observe(summary, chapters);
    return ComicDetails(summary, chapters: chapters);
  }

  @override
  Future<bool> supportsComments(ComicIdentity comic) async => false;
  @override
  Future<bool> supportsLikes(ComicIdentity comic) async => false;
  @override
  Future<bool> supportsRecommendations(ComicIdentity comic) async => false;
  @override
  Future<Uint8List?> cover(ComicSummary summary) async => null;
  @override
  Future<Uint8List?> thumbnail(ComicSummary summary) async => null;
}

void main() {
  late _Following following;
  late _Comics comics;
  late _Preferences preferences;
  late _Favorites favorites;
  setUp(() {
    following = _Following();
    comics = _Comics(following);
    preferences = _Preferences();
    favorites = _Favorites();
  });
  tearDown(() => following.changes.close());

  Widget scope(Widget child) => ProviderScope(
    overrides: [
      followingRepositoryProvider.overrideWithValue(following),
      favoritesRepositoryProvider.overrideWithValue(favorites),
      comicRepositoryProvider.overrideWithValue(comics),
      preferencesStoreProvider.overrideWithValue(preferences),
      readerSettingsProvider.overrideWith(_Settings.new),
    ],
    child: MaterialApp(home: child),
  );

  testWidgets('empty page has no helper text or empty-state message', (
    tester,
  ) async {
    await tester.pumpWidget(scope(const FollowingPage()));
    await tester.pumpAndSettle();
    expect(find.text('自动检查'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.textContaining('暂无'), findsNothing);
    expect(find.text('有更新'), findsNothing);
    expect(find.text('其他追更'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('automatic check is only available in the settings dialog', (
    tester,
  ) async {
    await tester.pumpWidget(scope(const FollowingPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('追更设置'));
    await tester.pumpAndSettle();
    expect(find.text('追更设置'), findsOneWidget);
    final checkbox = tester.widget<CheckboxListTile>(
      find.byType(CheckboxListTile),
    );
    expect(checkbox.value, isFalse);
    expect(checkbox.subtitle, isNull);
    await tester.tap(find.text('自动检查'));
    await tester.pumpAndSettle();
    expect(preferences.enabled, isTrue);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('自动检查'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'shared rows expose all actions on long press and navigate to details',
    (tester) async {
      await following.add(comic, [old]);
      await tester.pumpWidget(scope(const FollowingPage()));
      await tester.pumpAndSettle();
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.byType(ComicListItem), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ComicListItem),
          matching: find.byType(IconButton),
        ),
        findsNothing,
      );
      await tester.longPress(find.byKey(ValueKey(comic.identity.key)));
      await tester.pumpAndSettle();
      for (final label in ['检查更新', '取消追更', '跳转详情', '添加收藏']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('跳转详情'));
      await tester.pumpAndSettle();
      expect(find.byType(ComicDetailPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'multiselect checks only selected comics and cancels following in bulk',
    (tester) async {
      const other = ComicSummary(
        sourceId: 'source',
        id: 'other',
        title: 'Other',
      );
      await following.add(comic, [old]);
      await following.add(other, [old]);
      comics.chapters = [old, added];
      await tester.pumpWidget(scope(const FollowingPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('多选'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(comic.identity.key)));
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('取消追更'), findsOneWidget);
      expect(find.text('添加到收藏'), findsOneWidget);
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      expect(comics.calls, 1);
      expect(following.entries[comic.identity.key]!.hasUpdates, isTrue);
      expect(following.entries[other.identity.key]!.hasUpdates, isFalse);
      expect(find.text('有更新'), findsOneWidget);
      expect(find.text('其他追更'), findsOneWidget);
      await tester.tap(find.byTooltip('多选'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2'), findsOneWidget);
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消追更'));
      await tester.pumpAndSettle();
      expect(find.text('取消追更 2 部作品？'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '取消追更'));
      await tester.pumpAndSettle();
      expect(following.entries, isEmpty);
      expect(find.byType(ComicListItem), findsNothing);
      expect(find.text('有更新'), findsNothing);
      expect(find.text('其他追更'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'single and bulk favorites use the shared folder selection flow',
    (tester) async {
      const other = ComicSummary(
        sourceId: 'source',
        id: 'other',
        title: 'Other',
      );
      await following.add(comic, [old]);
      await following.add(other, [old]);
      await tester.pumpWidget(scope(const FollowingPage()));
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(ValueKey(comic.identity.key)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加收藏'));
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteSelectionPage), findsOneWidget);
      expect(
        tester
            .widget<FavoriteSelectionPage>(find.byType(FavoriteSelectionPage))
            .items
            .single
            .identity
            .key,
        comic.identity.key,
      );
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(favorites.added.single.identity.key, comic.identity.key);
      favorites.added.clear();
      await tester.tap(find.byTooltip('多选'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加到收藏'));
      await tester.pumpAndSettle();
      final page = tester.widget<FavoriteSelectionPage>(
        find.byType(FavoriteSelectionPage),
      );
      expect(page.items.map((item) => item.identity.key).toSet(), {
        comic.identity.key,
        other.identity.key,
      });
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(favorites.added.length, 2);
      expect(find.text('已选 2'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'detail uses loaded directory without another request, and toggles membership',
    (tester) async {
      await tester.pumpWidget(scope(const ComicDetailPage(summary: comic)));
      await tester.pumpAndSettle();
      expect(comics.calls, 1);
      await tester.tap(find.widgetWithText(OutlinedButton, '追更'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text('已追更'), findsOneWidget);
      expect(comics.calls, 1);
      final entries = await tester.runAsync(() => following.watch().first);
      expect(entries!.single.known, {'old'});
      expect(entries.single.hasUpdates, isFalse);
      await tester.tap(find.widgetWithText(OutlinedButton, '已追更'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, '追更'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'page checks, groups updates, reports failure and retries without losing updates',
    (tester) async {
      await tester.runAsync(() => following.add(comic, [old]));
      comics.chapters = [old, added];
      await tester.pumpWidget(scope(const FollowingPage()));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text('其他追更'), findsOneWidget);
      await tester.tap(find.byTooltip('检查全部'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text('有更新'), findsOneWidget);
      expect(find.textContaining('1 个新章节 · New'), findsOneWidget);
      comics.fail = true;
      await tester.tap(find.byTooltip('检查全部'));
      await tester.pumpAndSettle();
      expect(find.textContaining('检查失败：'), findsOneWidget);
      expect(find.text('有更新'), findsOneWidget);
      comics.fail = false;
      await tester.tap(find.byTooltip('检查全部'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('检查失败：'), findsNothing);
      await tester.runAsync(() => following.opened(comic.identity, 'new'));
      await tester.pumpAndSettle();
      expect(find.text('有更新'), findsNothing);
      expect(find.text('其他追更'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'opening reader clears update immediately without reaching last page',
    (tester) async {
      await tester.runAsync(() async {
        await following.add(comic, [old]);
        await following.observe(comic, [old, added]);
      });
      await tester.pumpWidget(
        scope(ReaderPage(chapter: _Chapter(), comic: comic, chapterId: 'new')),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      final entry = (await tester.runAsync(() => following.watch().first))!
          .single;
      expect(entry.unread, isEmpty);
      expect(entry.opened, contains('new'));
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'home preview prioritizes updates and membership stream stays live',
    () async {
      const other = ComicSummary(
        sourceId: 'other',
        id: 'other',
        title: 'Other',
      );
      await following.add(comic, [old]);
      await following.add(other, [old]);
      await following.observe(comic, [old, added]);
      final container = ProviderContainer(
        overrides: [followingRepositoryProvider.overrideWithValue(following)],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        homePreviewProvider(HomeCard.following),
        (_, _) {},
      );
      addTearDown(subscription.close);
      final preview = await container.read(
        homePreviewProvider(HomeCard.following).future,
      );
      expect(preview.first.id, 'comic');
      final entries = container.listen(followingEntriesProvider, (_, _) {});
      addTearDown(entries.close);
      expect((await container.read(followingEntriesProvider.future)).length, 2);
    },
  );
}
