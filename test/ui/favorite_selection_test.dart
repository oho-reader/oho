import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/ui/favorites/favorite_editing_view_model.dart';

const _one = FavoriteItem(ComicIdentity('site', 'one'), 'Comic one');
const _two = FavoriteItem(ComicIdentity('site', 'two'), 'Comic two');
const _snapshot = FavoritesSnapshot(lists: [(id: 1, name: 'Local list')]);

class _Favorites implements FavoritesRepository {
  Set<int>? saved;
  bool fail = false;
  FavoritesSnapshot snapshot = _snapshot;
  @override
  Stream<FavoritesSnapshot> watch() => Stream.value(snapshot);
  @override
  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) async {
    if (fail) throw StateError('Internal local failure');
    saved = {...listIds};
    snapshot = FavoritesSnapshot(
      lists: _snapshot.lists,
      memberships: [
        for (final id in listIds)
          (listId: id, source: 'site', comicId: 'one', addedAt: 1),
      ],
    );
  }

  @override
  Future<void> setLists(FavoriteItem item, Set<int> listIds) =>
      add([item], listIds);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registry implements SourceRegistry {
  @override
  List<CategorySource> get favoriteSources => [
    const CategorySource('site', 'Site', 'test'),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sources implements SourceRepository {
  _Sources(this.instance);
  final _Instance instance;
  @override
  SourceRegistry get registry => _Registry();
  @override
  Future<SourceInstance> load(String id) async => instance;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Instance implements SourceInstance {
  bool single = true;
  String stateMode = 'membership';
  bool favorited = false;
  List<String>? assignment = [];
  bool readFails = false;
  bool unknown = false;
  bool writeFails = false;
  bool records = false;
  final calls = <String>[];
  final writes = <(String, Map<String, Object?>)>[];
  final capabilities = <String, List<String>>{};
  List<Map<String, Object?>> pageItems = [];
  Completer<void>? writeGate;
  @override
  SourceManifest get manifest => const SourceManifest({'id': 'site'});
  @override
  Map<String, Object?> get description => {
    'favorites': {
      'folders': true,
      'membership': single ? 'single' : 'multiple',
      'state': stateMode,
    },
  };
  @override
  String pagination(String method) => 'page';
  @override
  Map<String, Object?> pageArguments(
    String method,
    int page, {
    String? cursor,
    Map<String, Object?>? seek,
  }) => {'page': page};
  @override
  bool supports(String method) => switch (method) {
    'getFavoriteStates' => stateMode != 'none',
    'removeFavoriteRecords' => records,
    'removeFavorite' => !records,
    _ => true,
  };
  @override
  Future<Object?> call(
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    calls.add(method);
    switch (method) {
      case 'getFavoriteFolders':
        return [
          for (final id in ['a', 'b'])
            {
              'id': id,
              'name': 'Network $id',
              'capabilities': capabilities[id] ?? ['add', 'remove'],
            },
        ];
      case 'getFavoriteStates':
        if (readFails) throw StateError('Internal read failure');
        return [
          for (final id in args['comicIds'] as List<String>)
            {
              'comicId': id,
              'isFavorited': unknown ? null : favorited,
              'folderIds': assignment,
            },
        ];
      case 'getFavoriteComics':
        return {'items': pageItems, 'totalPages': 1};
      case 'setFavorite':
      case 'addFavorite':
      case 'removeFavorite':
      case 'removeFavoriteRecords':
        writes.add((method, args));
        await writeGate?.future;
        if (writeFails) {
          throw const SourceException('timeout', 'Internal write failure');
        }
        if (method == 'setFavorite') {
          favorited = args['folderId'] != null;
          assignment = stateMode == 'presence'
              ? null
              : [if (favorited) args['folderId'] as String];
        }
        return null;
      default:
        throw UnimplementedError(method);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CheckboxListTile _checkbox(WidgetTester tester, String title) =>
    tester.widget<CheckboxListTile>(
      find.ancestor(
        of: find.text(title),
        matching: find.byType(CheckboxListTile),
      ),
    );

void main() {
  late _Favorites local;
  late _Instance remote;
  late _Sources sources;
  setUp(() {
    local = _Favorites();
    remote = _Instance();
    sources = _Sources(remote);
  });
  FavoriteEditingViewModel model({List<FavoriteItem> items = const [_one]}) {
    final value = FavoriteEditingViewModel(local, items, sources, false);
    value.initialize(_snapshot);
    addTearDown(value.dispose);
    return value;
  }

  Future<void> mount(
    WidgetTester tester, {
    bool batch = false,
    bool network = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  if (batch) {
                    await openAddToFavorites(context, local, [_one]);
                  } else {
                    await openEditFavoriteLists(
                      context,
                      local,
                      _one,
                      sources: sources,
                    );
                  }
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    if (network && !batch) {
      await tester.tap(find.text('网络'));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('batch entry is local-only even with one selected comic', (
    tester,
  ) async {
    await mount(tester, batch: true);
    expect(find.text('网络'), findsNothing);
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(local.saved, {1});
    expect(remote.calls, isEmpty);
  });

  test('multi-comic models never load or write network favorites', () async {
    final value = model(items: [_one, _two]);
    expect(value.networkSource, null);
    await value.loadNetwork();
    expect(remote.calls, isEmpty);
    await value.save({1});
    expect(local.saved, {1});
  });

  testWidgets('single editing defaults to local without network requests', (
    tester,
  ) async {
    await mount(tester, network: false);
    expect(find.text('Local list'), findsOneWidget);
    expect(remote.calls, isEmpty);
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(local.saved, {1});
    expect(remote.calls, isEmpty);
  });

  testWidgets(
    'membership edits preserve drafts across tabs without extra reads',
    (tester) async {
      remote.favorited = true;
      remote.assignment = ['a'];
      await mount(tester);
      expect(_checkbox(tester, 'Network a').value, true);
      await tester.tap(find.text('Network b'));
      await tester.tap(find.text('本地'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('网络'));
      await tester.pumpAndSettle();
      expect(_checkbox(tester, 'Network b').value, true);
      expect(remote.calls, ['getFavoriteFolders', 'getFavoriteStates']);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(remote.writes.single.$1, 'setFavorite');
      expect(remote.writes.single.$2, {'comicId': 'one', 'folderId': 'b'});
      expect(find.text('Open'), findsOneWidget);
      expect(
        remote.calls.where((call) => call == 'getFavoriteStates').length,
        1,
      );
    },
  );

  testWidgets(
    'presence favorite shows cancellation without invented folder selection',
    (tester) async {
      remote.stateMode = 'presence';
      remote.favorited = true;
      remote.assignment = null;
      await mount(tester);
      expect(find.text('Network a'), findsNothing);
      expect(_checkbox(tester, '已收藏').value, true);
      await tester.tap(find.text('已收藏'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(remote.writes.single.$1, 'setFavorite');
      expect(remote.writes.single.$2, {'comicId': 'one', 'folderId': null});
      expect(remote.calls, [
        'getFavoriteFolders',
        'getFavoriteStates',
        'setFavorite',
      ]);
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets(
    'presence unfavorited comic selects an add target with no readback',
    (tester) async {
      remote.stateMode = 'presence';
      remote.assignment = null;
      await mount(tester);
      expect(find.text('已收藏'), findsNothing);
      await tester.tap(find.text('Network b'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(remote.writes.single.$1, 'setFavorite');
      expect(remote.writes.single.$2, {'comicId': 'one', 'folderId': 'b'});
      expect(remote.calls, [
        'getFavoriteFolders',
        'getFavoriteStates',
        'setFavorite',
      ]);
    },
  );

  test(
    'presence favorites cannot be moved and cancellation draft can be undone',
    () async {
      remote.stateMode = 'presence';
      remote.favorited = true;
      remote.assignment = null;
      final value = model();
      await value.loadNetwork();
      expect(value.canSelectNetwork(value.folders.first), false);
      value.selectNetworkCancellation(true);
      value.selectNetworkCancellation(false);
      expect(value.hasNetworkEdits, false);
      await value.save(null);
      expect(remote.writes, isEmpty);
    },
  );

  testWidgets(
    'unsupported state exposes explicit additions with no state query',
    (tester) async {
      remote.stateMode = 'none';
      remote.single = false;
      remote.records = true;
      await mount(tester);
      expect(remote.calls, ['getFavoriteFolders']);
      await tester.tap(find.text('Network a'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(remote.writes.single.$1, 'addFavorite');
      expect(remote.writes.single.$2, {
        'folderId': 'a',
        'comicIds': ['one'],
      });
      expect(remote.calls, ['getFavoriteFolders', 'addFavorite']);
    },
  );

  test(
    'unsupported state allows another explicit add in a new editor',
    () async {
      remote.stateMode = 'none';
      remote.single = false;
      for (var i = 0; i < 2; i++) {
        final value = model();
        await value.loadNetwork();
        value.selectNetwork(value.folders.first, true);
        await value.save(null);
      }
      expect(remote.writes.length, 2);
    },
  );

  test(
    'unknown single assignment is rejected only in membership mode',
    () async {
      remote.favorited = true;
      remote.assignment = null;
      final value = model();
      await value.loadNetwork();
      expect(value.networkReady, false);
      expect(value.networkError, contains('收藏状态不完整'));
      expect(remote.writes, isEmpty);
    },
  );

  test(
    'a failed supported read never becomes unsupported-state add mode',
    () async {
      remote.stateMode = 'presence';
      remote.readFails = true;
      final value = model();
      await value.loadNetwork();
      expect(value.networkReady, false);
      expect(value.networkError, isNotNull);
    },
  );

  test(
    'record deletion does not enable removal from the comic editor',
    () async {
      remote.single = false;
      remote.records = true;
      remote.favorited = true;
      remote.assignment = ['a'];
      final value = model();
      await value.loadNetwork();
      expect(value.canSelectNetwork(value.folders.first), false);
      value.selectNetwork(value.folders.first, false);
      expect(value.hasNetworkEdits, false);
    },
  );

  test('read-only membership cannot be moved or removed', () async {
    remote.favorited = true;
    remote.assignment = ['a'];
    remote.capabilities['a'] = [];
    final value = model();
    await value.loadNetwork();
    expect(value.canSelectNetwork(value.folders.first), false);
    expect(value.canSelectNetwork(value.folders.last), false);
  });

  testWidgets(
    'all write failures stay on page error and refresh discards draft without replay',
    (tester) async {
      remote.stateMode = 'presence';
      remote.assignment = null;
      remote.writeFails = true;
      await mount(tester);
      await tester.tap(find.text('Network b'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('收藏操作失败或结果未确认，请刷新后重试'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Open').hitTestable(), findsNothing);
      expect(remote.writes.length, 1);
      remote.writeFails = false;
      remote.favorited =
          true; // The timed-out write may have reached the server.
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(_checkbox(tester, '已收藏').value, true);
      expect(remote.writes.length, 1);
      expect(
        remote.calls.where((call) => call == 'getFavoriteStates').length,
        2,
      );
    },
  );

  testWidgets(
    'unsupported-state write failure uses the same error and refresh',
    (tester) async {
      remote.stateMode = 'none';
      remote.single = false;
      remote.writeFails = true;
      await mount(tester);
      await tester.tap(find.text('Network a'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('刷新'), findsOneWidget);
      remote.writeFails = false;
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(_checkbox(tester, 'Network a').value, false);
      expect(remote.writes.length, 1);
      expect(
        remote.calls.where((call) => call == 'getFavoriteStates'),
        isEmpty,
      );
    },
  );

  testWidgets('local write failures also stay on page error', (tester) async {
    local.fail = true;
    await mount(tester, batch: true);
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    local.fail = false;
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(_checkbox(tester, 'Local list').value, false);
    expect(local.saved, null);
  });

  testWidgets(
    'refresh preserves committed local changes after a network write failure',
    (tester) async {
      remote.stateMode = 'presence';
      remote.assignment = null;
      remote.writeFails = true;
      await mount(tester, network: false);
      await tester.tap(find.text('Local list'));
      await tester.pump();
      await tester.tap(find.text('网络'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Network b'));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(local.saved, {1});
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本地'));
      await tester.pumpAndSettle();
      expect(_checkbox(tester, 'Local list').value, true);
      expect(remote.writes.length, 1);
    },
  );

  test('save is single flight', () async {
    remote.writeGate = Completer<void>();
    final value = model();
    await value.loadNetwork();
    value.selectNetwork(value.folders.first, true);
    final saving = value.save(null);
    await Future<void>.delayed(Duration.zero);
    expect(await value.save(null), false);
    remote.writeGate!.complete();
    await saving;
    expect(remote.writes.length, 1);
  });

  test('duplicate comics preserve distinct records and delete exactly the selected record', () async {
    remote.single = false;
    remote.stateMode = 'none';
    remote.records = true;
    remote.pageItems = [
      for (final record in ['901', '902'])
        {
          'id': 'one',
          'favoriteId': record,
          'title': 'Comic one',
          'fields': <String, Object?>{},
        },
    ];
    final service = await SourceFavoritesRepository.load(sources, 'site');
    final folders = await service.folders();
    final page = await service.page('a', 1);
    expect(page.items.map((entry) => entry.summary.id), ['one', 'one']);
    expect(page.items.map((entry) => entry.key).toSet().length, 2);
    await service.removeEntries(folders.first, [page.items.last]);
    expect(remote.writes.single.$1, 'removeFavoriteRecords');
    expect(remote.writes.single.$2, {
      'folderId': 'a',
      'favoriteIds': ['902'],
    });
    expect(remote.calls, [
      'getFavoriteFolders',
      'getFavoriteComics',
      'removeFavoriteRecords',
    ]);
  });

  test('sources without separate record IDs default to the comic ID', () async {
    remote.pageItems = [
      {'id': 'one', 'title': 'Comic one', 'fields': <String, Object?>{}},
    ];
    final service = await SourceFavoritesRepository.load(sources, 'site');
    final page = await service.page('a', 1);
    expect(page.items.single.favoriteId, 'one');
  });

  test('duplicate record IDs are still invalid', () async {
    remote.pageItems = [
      for (var i = 0; i < 2; i++)
        {
          'id': 'one',
          'favoriteId': '901',
          'title': 'Comic one',
          'fields': <String, Object?>{},
        },
    ];
    final service = await SourceFavoritesRepository.load(sources, 'site');
    await expectLater(service.page('a', 1), throwsA(isA<SourceException>()));
  });

  test('SourceFavoritesRepository owns cursor list cache and invalidates heads on mutations', () async {
    final cache = ComicCache();
    addTearDown(cache.close);
    final service = await SourceFavoritesRepository.load(
      sources,
      'site',
      cache: cache,
    );
    final folders = await service.folders();
    final folderCache = service.listCache('a')!;
    final otherCache = service.listCache('b')!;
    expect(identical(service.listCache('a'), folderCache), isTrue);
    expect(identical(folderCache, otherCache), isFalse);
    expect(folderCache.refreshHead, isFalse);

    await service.add(folders.first, ['one']);
    expect(folderCache.refreshHead, isTrue);
    expect(otherCache.refreshHead, isTrue);

    folderCache.refreshHead = false;
    otherCache.refreshHead = false;
    service.refreshListHeads();
    expect(folderCache.refreshHead, isTrue);
    expect(otherCache.refreshHead, isTrue);
  });
}
