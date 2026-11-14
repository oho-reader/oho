import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/ui/favorites/favorite_editing_view_model.dart';
import 'package:oho/ui/favorites/single_membership.dart';

const _one = FavoriteItem(ComicIdentity('site', 'one'), 'Comic one');
const _two = FavoriteItem(ComicIdentity('site', 'two'), 'Comic two');
const _snapshot = FavoritesSnapshot(lists: [(id: 1, name: 'Local list')]);

class _Favorites implements FavoritesRepository {
  Set<int>? saved;
  bool fail = false;

  @override
  Stream<FavoritesSnapshot> watch() => Stream.value(_snapshot);

  @override
  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) async {
    if (fail) throw StateError('Long internal local error');
    saved = {...listIds};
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
  bool readFails = false;
  bool unknown = false;
  bool contradictory = false;
  bool foldersFail = false;
  bool emptyFolders = false;
  bool statesSupported = true;
  bool unknownFolders = false;
  final capabilities = <String, List<String>>{};
  final failWrites = <String>{};
  final memberships = <String, List<String>>{'one': [], 'two': []};
  final writes = <List<Object?>>[];
  Completer<void>? readGate;
  Completer<void>? writeGate;
  int reads = 0;
  int folderReads = 0;

  @override
  SourceManifest get manifest => const SourceManifest({'id': 'site'});

  @override
  Map<String, Object?> get description => {
    'favorites': {
      'folders': true,
      'membership': single ? 'single' : 'multiple',
    },
  };

  @override
  bool supports(String method) =>
      method != 'getFavoriteStates' || statesSupported;

  @override
  Future<Object?> call(
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    switch (method) {
      case 'getFavoriteFolders':
        folderReads++;
        if (foldersFail) {
          throw const SourceException(
            'invalidData',
            'Invalid categories response',
          );
        }
        return [
          for (final id in emptyFolders ? <String>[] : ['a', 'b'])
            {
              'id': id,
              'name': 'Network $id',
              'capabilities': capabilities[id] ?? ['add', 'remove'],
            },
        ];
      case 'getFavoriteStates':
        reads++;
        await readGate?.future;
        if (readFails) throw StateError('Long internal read error');
        return [
          for (final id in args['comicIds'] as List<String>)
            {
              'comicId': id,
              'isFavorited': unknown
                  ? null
                  : !contradictory && memberships[id]!.isNotEmpty,
              'folderIds': unknown || unknownFolders
                  ? null
                  : [...memberships[id]!],
            },
        ];
      case 'setFavorite':
      case 'addFavorite':
      case 'removeFavorite':
        final ids = method == 'setFavorite'
            ? [args['comicId'] as String]
            : List<String>.from(args['comicIds'] as List);
        final folder = args['folderId'] as String?;
        writes.add([method, folder, ids]);
        await writeGate?.future;
        for (final id in ids) {
          if (failWrites.contains(id)) {
            throw const SourceException(
              'outcomeUnknown',
              'Long internal write error',
            );
          }
          if (method == 'setFavorite') {
            memberships[id] = [?folder];
          } else if (method == 'addFavorite') {
            memberships[id] = {...memberships[id]!, folder!}.toList();
          } else {
            memberships[id]!.remove(folder);
          }
        }
        return null;
      default:
        throw UnimplementedError(method);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _ready(FavoriteEditingViewModel model) async {
  await model.loadNetwork();
  while (model.networkLoading) {
    await Future<void>.delayed(Duration.zero);
  }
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
    bool removal = false,
    bool network = true,
    bool supported = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  if (removal) {
                    final service = await SourceFavoritesRepository.load(
                      sources,
                      'site',
                    );
                    final folders = await service.folders();
                    if (!context.mounted) return;
                    await openSingleFavoriteRemoval(context, service, [
                      _one,
                    ], folders);
                  } else {
                    await openAddToFavorites(context, local, [
                      _one,
                    ], sources: supported ? sources : null);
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    if (network && !removal && supported) {
      await tester.tap(find.text('网络'));
      await tester.pump();
    }
  }

  testWidgets('defaults to local and saves without any network requests', (
    tester,
  ) async {
    await mount(tester, network: false);
    await tester.pumpAndSettle();
    expect(find.text('Local list'), findsOneWidget);
    expect(find.text('Network a'), findsNothing);
    expect(remote.folderReads, 0);
    expect(remote.reads, 0);
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(local.saved, {1});
    expect(remote.folderReads, 0);
    expect(remote.reads, 0);
    expect(remote.writes, isEmpty);
  });

  testWidgets('switches preserve drafts and reuse network state until closed', (
    tester,
  ) async {
    await mount(tester, network: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local list'));
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    expect(remote.folderReads, 1);
    expect(remote.reads, 1);
    await tester.tap(find.text('Network b'));
    await tester.tap(find.text('本地'));
    await tester.pumpAndSettle();
    expect(_checkbox(tester, 'Local list').value, true);
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    expect(_checkbox(tester, 'Network b').value, true);
    expect(remote.folderReads, 1);
    expect(remote.reads, 1);
    expect(remote.writes, isEmpty);
    await tester.tap(find.text('本地'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(local.saved, {1});
    expect(remote.writes, [
      [
        'setFavorite',
        'b',
        ['one'],
      ],
    ]);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Local list'), findsOneWidget);
    expect(find.text('Network b'), findsNothing);
    expect(remote.folderReads, 1);
    expect(remote.reads, 1);
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    expect(remote.folderReads, 2);
    expect(remote.reads, 2);
  });

  testWidgets('hides the selector when network favorites are unsupported', (
    tester,
  ) async {
    await mount(tester, supported: false);
    await tester.pumpAndSettle();
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.text('Local list'), findsOneWidget);
    expect(remote.folderReads, 0);
    expect(remote.reads, 0);
  });

  testWidgets(
    'loads before showing network checkboxes and matches local layout',
    (tester) async {
      remote.readGate = Completer<void>();
      remote.memberships['one'] = ['a'];
      await mount(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Network a'), findsNothing);
      expect(find.text('Local list'), findsNothing);
      remote.readGate!.complete();
      await tester.pumpAndSettle();
      expect(_checkbox(tester, 'Network a').value, true);
      expect(_checkbox(tester, 'Network b').value, false);
      final affinity = _checkbox(tester, 'Network a').controlAffinity;
      await tester.tap(find.text('本地'));
      await tester.pumpAndSettle();
      expect(_checkbox(tester, 'Local list').controlAffinity, affinity);
      expect(find.textContaining('每册'), findsNothing);
      expect(find.textContaining('核对'), findsNothing);
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.text('保存'), findsOneWidget);
    },
  );

  testWidgets('single selection is a draft and cancel sends no writes', (
    tester,
  ) async {
    remote.memberships['one'] = ['a'];
    await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network b'));
    await tester.pump();
    expect(_checkbox(tester, 'Network a').value, false);
    expect(_checkbox(tester, 'Network b').value, true);
    expect(remote.writes, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(remote.writes, isEmpty);
    expect(local.saved, isNull);
  });

  testWidgets('moves only on save and closes after success', (tester) async {
    remote.memberships['one'] = ['a'];
    await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network b'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(remote.writes, [
      [
        'setFavorite',
        'b',
        ['one'],
      ],
    ]);
    expect(find.byType(FavoriteSelectionPage), findsNothing);
  });

  testWidgets('removing the checked folder submits removal only on save', (
    tester,
  ) async {
    remote.memberships['one'] = ['a'];
    await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network a'));
    expect(remote.writes, isEmpty);
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(remote.writes, [
      [
        'setFavorite',
        null,
        ['one'],
      ],
    ]);
  });

  testWidgets('read failure shows its reason and does not block local save', (
    tester,
  ) async {
    remote.readFails = true;
    await mount(tester);
    await tester.pumpAndSettle();
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('无法加载网络收藏'), findsOneWidget);
    expect(find.textContaining('Long internal read error'), findsOneWidget);
    expect(find.text('Network a'), findsNothing);
    await tester.tap(find.text('本地'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(local.saved, {1});
    expect(remote.writes, isEmpty);
    expect(find.byType(FavoriteSelectionPage), findsNothing);
  });

  testWidgets(
    'unknown state is not rendered as unchecked and can be refreshed',
    (tester) async {
      remote.unknown = true;
      await mount(tester);
      await tester.pumpAndSettle();
      expect(find.text('Network a'), findsNothing);
      expect(find.textContaining('收藏状态不完整'), findsOneWidget);
      remote.unknown = false;
      remote.memberships['one'] = ['b'];
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(_checkbox(tester, 'Network b').value, true);
      expect(remote.writes, isEmpty);
    },
  );

  testWidgets('folder failures show the reason and retry recovers', (
    tester,
  ) async {
    remote.foldersFail = true;
    await mount(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('Invalid categories response'), findsOneWidget);
    expect(find.text('Network a'), findsNothing);
    remote.foldersFail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Invalid categories response'), findsNothing);
    expect(find.text('Network a'), findsOneWidget);
    expect(remote.writes, isEmpty);
  });

  testWidgets('an empty folder list stays blank without an error or retry', (
    tester,
  ) async {
    remote.emptyFolders = true;
    await mount(tester);
    await tester.pumpAndSettle();
    expect(find.text('网络收藏'), findsOneWidget);
    expect(find.text('Network a'), findsNothing);
    expect(find.text('错误'), findsNothing);
    expect(find.text('重试'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(remote.writes, isEmpty);
  });

  testWidgets('removal read failures show the reason and can be retried', (
    tester,
  ) async {
    remote.readFails = true;
    await mount(tester, removal: true);
    await tester.pumpAndSettle();
    expect(find.textContaining('Long internal read error'), findsOneWidget);
    remote.readFails = false;
    remote.memberships['one'] = ['a'];
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Long internal read error'), findsNothing);
    expect(find.text('Comic one'), findsOneWidget);
    expect(remote.writes, isEmpty);
  });

  testWidgets(
    'sources without state reads offer explicit bookshelf additions',
    (tester) async {
      remote.single = false;
      remote.statesSupported = false;
      await mount(tester);
      await tester.pumpAndSettle();
      expect(remote.reads, 0);
      expect(find.text('错误'), findsNothing);
      expect(find.text('添加到此书架（当前归属未知）'), findsNothing);
      expect(_checkbox(tester, 'Network a').tristate, false);
      await tester.tap(find.text('Network a'));
      await tester.pump();
      await tester.tap(find.text('Network a'));
      await tester.pump();
      expect(remote.writes, isEmpty);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Network b'));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(remote.writes, [
        [
          'addFavorite',
          'b',
          ['one'],
        ],
      ]);
    },
  );

  test('single unknown folder membership permits an explicit target', () async {
    remote.unknownFolders = true;
    remote.memberships['one'] = ['a'];
    final value = model();
    await _ready(value);
    expect(value.networkReady, true);
    expect(value.networkAddOnly, true);
    expect(value.networkSelection('a'), false);
    value.selectNetwork(value.folders.last, true);
    await value.save(null);
    expect(remote.writes, [
      [
        'setFavorite',
        'b',
        ['one'],
      ],
    ]);
  });

  test(
    'clearing an explicit target never removes unknown single membership',
    () async {
      remote.unknownFolders = true;
      remote.memberships['one'] = ['a'];
      final value = model();
      await _ready(value);
      value.selectNetwork(value.folders.last, true);
      value.selectNetwork(value.folders.last, false);
      expect(value.hasNetworkEdits, false);
      await value.save(null);
      expect(remote.writes, isEmpty);
    },
  );

  test(
    'unknown single membership does not enable remove-only folders',
    () async {
      remote.unknownFolders = true;
      remote.memberships['one'] = ['a'];
      remote.capabilities['b'] = ['remove'];
      final value = model();
      await _ready(value);
      expect(value.canSelectNetwork(value.folders.last), false);
      value.selectNetwork(value.folders.last, true);
      await value.save(null);
      expect(remote.writes, isEmpty);
    },
  );

  test(
    'known favorite with unknown bookshelf permits additions but no removals',
    () async {
      remote.single = false;
      remote.unknownFolders = true;
      remote.memberships['one'] = ['a'];
      final value = model();
      await _ready(value);
      expect(value.networkReady, true);
      expect(value.networkAddOnly, true);
      value.selectNetwork(value.folders.first, true);
      value.selectNetwork(value.folders.first, false);
      expect(value.hasNetworkEdits, false);
      value.selectNetwork(value.folders.last, true);
      await value.save(null);
      expect(remote.writes, [
        [
          'addFavorite',
          'b',
          ['one'],
        ],
      ]);
    },
  );

  test(
    'unknown bookshelf never enables additions to read-only folders',
    () async {
      remote.single = false;
      remote.statesSupported = false;
      remote.capabilities['a'] = ['remove'];
      final value = model();
      await _ready(value);
      expect(value.canSelectNetwork(value.folders.first), false);
      value.selectNetwork(value.folders.first, true);
      expect(value.hasNetworkEdits, false);
      expect(remote.writes, isEmpty);
    },
  );

  test(
    'failed state requests are not silently downgraded to add-only mode',
    () async {
      remote.single = false;
      remote.readFails = true;
      final value = model();
      await _ready(value);
      expect(value.networkReady, false);
      expect(value.networkError, contains('Long internal read error'));
    },
  );

  testWidgets(
    'uncertain explicit additions report an unknown outcome without retry',
    (tester) async {
      remote.single = false;
      remote.statesSupported = false;
      remote.failWrites.add('one');
      await mount(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Network a'));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('网络收藏结果未知，请到网站核对；未自动重试'), findsOneWidget);
      expect(remote.writes, hasLength(1));
      expect(remote.reads, 0);
    },
  );

  testWidgets('failed writes close with a short snackbar and are not retried', (
    tester,
  ) async {
    remote.failWrites.add('one');
    await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local list'));
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network a'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    expect(find.text('网络收藏保存失败'), findsOneWidget);
    expect(find.textContaining('internal'), findsNothing);
    expect(remote.writes, hasLength(1));
    expect(local.saved, {1});
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(remote.reads, 1);
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    expect(_checkbox(tester, 'Network a').value, false);
    expect(remote.reads, 2);
    expect(remote.writes, hasLength(1));
  });

  testWidgets('a local failure also closes with a concise snackbar', (
    tester,
  ) async {
    local.fail = true;
    await mount(tester, network: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    expect(find.text('本地收藏保存失败'), findsOneWidget);
    expect(find.textContaining('internal'), findsNothing);
  });

  testWidgets('save is single flight and back is blocked during submission', (
    tester,
  ) async {
    remote.writeGate = Completer<void>();
    await mount(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network a'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(remote.writes, hasLength(1));
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    final context = tester.element(find.byType(FavoriteSelectionPage));
    expect(await Navigator.of(context).maybePop(), true);
    await tester.pump();
    expect(find.byType(FavoriteSelectionPage), findsOneWidget);
    remote.writeGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    expect(remote.writes, hasLength(1));
  });

  testWidgets(
    'standalone removal has no technical instructions and exits on failure',
    (tester) async {
      remote.memberships['one'] = ['a'];
      remote.failWrites.add('one');
      await mount(tester, removal: true);
      await tester.pumpAndSettle();
      expect(find.textContaining('重试'), findsNothing);
      expect(find.textContaining('同目标'), findsNothing);
      expect(remote.writes, isEmpty);
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(find.text('网络收藏移除失败'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(remote.writes, hasLength(1));
    },
  );

  test('multi-membership edits preserve other folders and skip unchanged membership', () async {
    remote.single = false;
    remote.memberships['one'] = ['a', 'b'];
    final value = model();
    await _ready(value);
    expect(value.networkSelection('a'), true);
    expect(value.networkSelection('b'), true);
    value.selectNetwork(value.folders.first, false);
    expect(remote.writes, isEmpty);
    await value.save(null);
    expect(remote.writes, [
      [
        'removeFavorite',
        'a',
        ['one'],
      ],
    ]);
    expect(remote.memberships['one'], ['b']);
  });

  test(
    'batch has mixed selection and writes only the changed comics',
    () async {
      remote.memberships['one'] = ['a'];
      final value = model(items: [_one, _two]);
      await _ready(value);
      expect(value.networkSelection('a'), isNull);
      value.selectNetwork(value.folders.first, true);
      expect(remote.writes, isEmpty);
      await value.save(null);
      expect(remote.writes, [
        [
          'setFavorite',
          'a',
          ['two'],
        ],
      ]);
    },
  );

  test(
    'batch partial failure completes without rollback or automatic retry',
    () async {
      remote.failWrites.add('one');
      final value = model(items: [_one, _two]);
      await _ready(value);
      value.selectNetwork(value.folders.first, true);
      expect(await value.save(null), true);
      expect(value.error, '网络收藏保存失败');
      expect(remote.writes, hasLength(2));
      expect(remote.memberships['two'], ['a']);
      expect(value.changed, true);
      expect(await value.save(null), false);
    },
  );

  test(
    'contradictory state stays unavailable instead of showing a checkbox',
    () async {
      remote.memberships['one'] = ['a'];
      remote.contradictory = true;
      final value = model();
      await _ready(value);
      expect(value.networkReady, false);
      expect(value.networkError, contains('收藏状态不完整'));
      expect(remote.writes, isEmpty);
    },
  );

  test('read-only memberships cannot be removed or moved in a batch', () async {
    remote.memberships['one'] = ['a'];
    remote.capabilities['a'] = [];
    final value = model(items: [_one, _two]);
    await _ready(value);
    expect(value.canSelectNetwork(value.folders.first), false);
    expect(value.canSelectNetwork(value.folders.last), false);
    value.selectNetwork(value.folders.last, true);
    expect(value.hasNetworkEdits, false);
    await value.save(null);
    expect(remote.writes, isEmpty);
  });

  test(
    'a pending add can be undone even if the folder only supports adding',
    () async {
      remote.capabilities['a'] = ['add'];
      final value = model();
      await _ready(value);
      value.selectNetwork(value.folders.first, true);
      expect(value.canSelectNetwork(value.folders.first), true);
      value.selectNetwork(value.folders.first, false);
      await value.save(null);
      expect(remote.writes, isEmpty);
    },
  );

  test(
    'a remove-only mixed folder can be unchecked without adding membership',
    () async {
      remote.single = false;
      remote.capabilities['a'] = ['remove'];
      remote.memberships['one'] = ['a'];
      final value = model(items: [_one, _two]);
      await _ready(value);
      final folder = value.folders.first;
      expect(value.networkSelection('a'), isNull);
      expect(value.canSelectNetwork(folder), true);
      expect(value.nextNetworkSelection(folder), false);
      value.selectNetwork(folder, value.nextNetworkSelection(folder));
      await value.save(null);
      expect(remote.writes, [
        [
          'removeFavorite',
          'a',
          ['one'],
        ],
      ]);
    },
  );

  testWidgets('local saving does not wait for network loading', (tester) async {
    remote.readGate = Completer<void>();
    await mount(tester);
    await tester.tap(find.text('本地'));
    await tester.pump();
    await tester.tap(find.text('Local list'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(local.saved, {1});
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    remote.readGate!.complete();
    await tester.pumpAndSettle();
    expect(remote.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('reverting a draft makes no network requests', () async {
    remote.memberships['one'] = ['a'];
    final value = model();
    await _ready(value);
    value.selectNetwork(value.folders.last, true);
    value.selectNetwork(value.folders.first, true);
    await value.save(null);
    expect(remote.writes, isEmpty);
  });
}
