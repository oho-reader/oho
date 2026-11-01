import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../models/comics/pagination.dart';
import '../../models/favorites/favorites.dart';
import '../../models/favorites/view_settings.dart';
import '../../services/favorites/network_favorites.dart';
import '../history/history_controller.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/comic_tags.dart';
import '../shared/comic_source_badge.dart';
import '../shared/content_controller.dart';
import '../shared/favorite_dialogs.dart';
import '../shared/library_content.dart';
import '../shared/library_metadata.dart';
import '../shared/main_page_actions.dart';
import 'favorite_folder_drawer.dart';
import 'favorite_management.dart';
import 'favorites_controller.dart';
import 'single_network_favorites.dart';

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key, this.onOpenSettings});
  final VoidCallback? onOpenSettings;
  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  final _presentation = LibraryContent();
  final _query = TextEditingController();
  String? _sourceId;
  String? _folderId;
  int _networkPage = 1;
  bool _searching = false;
  bool _busy = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _resetSearch() {
    _query.clear();
    _searching = false;
    _networkPage = 1;
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _message('操作失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveView(String key, FavoriteViewSettings settings) async {
    await ref.read(favoritesProvider)?.saveView(key, settings.encode());
    if (mounted) ref.invalidate(favoriteViewProvider(key));
  }

  void _refreshNetwork() {
    ref.invalidate(networkFavoriteFoldersProvider);
    ref.invalidate(networkFavoriteComicsProvider);
    ref.invalidate(networkFavoriteBrowserProvider);
  }

  void _showNetworkFolders() => setState(() {
    _folderId = null;
    _resetSearch();
  });

  Future<void> _deleteNetworkFolder(
    NetworkFavorites service,
    NetworkFavoriteFolder folder,
  ) async {
    if (await confirmFavoriteDeletion(context, folder.name, remote: true) !=
        true) {
      return;
    }
    await service.delete(folder);
    if (!mounted) return;
    if (_folderId == folder.id) _showNetworkFolders();
    _refreshNetwork();
  }

  Widget _networkFolderList(
    NetworkFavorites? service,
    List<NetworkFavoriteFolder> folders, {
    required bool loading,
    Object? error,
  }) {
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('无法加载收藏：$error'),
            TextButton(onPressed: _refreshNetwork, child: const Text('重试')),
          ],
        ),
      );
    }
    if (loading || service == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: () async {
        _refreshNetwork();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          for (final folder in folders)
            ListTile(
              leading: Icon(
                Icons.folder,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(folder.name),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _folderId = folder.id;
                _resetSearch();
              }),
              onLongPress: folder.capabilities.contains('delete')
                  ? () => _perform(() => _deleteNetworkFolder(service, folder))
                  : null,
            ),
          if (folders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('暂无网络收藏文件夹')),
            ),
          if (service.canCreate)
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('创建文件夹'),
              onTap: () => _perform(() async {
                final name = await editNetworkFolderName(context, service);
                if (name != null && mounted) _refreshNetwork();
              }),
            ),
        ],
      ),
    );
  }

  Future<void> _orderComics(
    FavoritesSnapshot snapshot,
    int? id,
    FavoriteViewSettings settings,
    String viewKey,
  ) async {
    final items = <String, String>{};
    if (id != null) {
      final comics = {
        for (final c in snapshot.inList(id)) c.identity.key: c.title,
      };
      for (final key in snapshot.customOrders[id] ?? comics.keys.toList()) {
        if (comics.containsKey(key)) items[key] = comics[key]!;
      }
    } else {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FavoriteOrderPage(
          title: '漫画自定义排序',
          items: items,
          onSave: (keys) async {
            await ref.read(favoritesProvider)!.reorderComics(id, keys);
            await _saveView(
              viewKey,
              settings.copyWith(sort: FavoriteSort.custom),
            );
          },
        ),
      ),
    );
  }

  Widget _toolbar(
    String name,
    String viewKey,
    FavoriteViewSettings settings,
    FavoritesSnapshot snapshot,
    int? selectedId, {
    NetworkFavorites? service,
    NetworkFavoriteFolder? folder,
    bool foldersOnly = false,
  }) => Column(
    children: [
      Builder(
        builder: (context) => IconTheme(
          data: IconThemeData(color: Theme.of(context).colorScheme.primary),
          child: Row(
            children: [
              if (service?.hasFolders == true && folder != null)
                IconButton(
                  tooltip: '返回文件夹',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _showNetworkFolders,
                )
              else
                IconButton(
                  tooltip: '打开文件夹',
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (_sourceId == null) ...[
                IconButton(
                  tooltip: '筛选与排序',
                  icon: const Icon(Icons.filter_list),
                  onPressed: () => _perform(() async {
                    final value = await showFavoriteFilters(context, settings);
                    if (value == null || !mounted) return;
                    await _saveView(viewKey, value);
                  }),
                ),
                IconButton(
                  tooltip: '搜索当前文件夹',
                  icon: const Icon(Icons.search),
                  onPressed: () => setState(() {
                    _searching = !_searching;
                    if (!_searching) _query.clear();
                  }),
                ),
              ],
              if (!foldersOnly &&
                  (selectedId != null && _sourceId == null || folder != null))
                PopupMenuButton<String>(
                  tooltip: '文件夹菜单',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (action) => _perform(() async {
                    final store = ref.read(favoritesProvider);
                    if (action == 'rename') {
                      if (service != null) {
                        await editNetworkFolderName(
                          context,
                          service,
                          folder: folder,
                        );
                        _refreshNetwork();
                      } else if (store != null) {
                        await showFavoriteListEditor(
                          context,
                          store,
                          list: snapshot.lists.firstWhere(
                            (l) => l.id == selectedId,
                          ),
                        );
                      }
                    }
                    if (!context.mounted) return;
                    if (action == 'delete') {
                      if (service != null) {
                        await _deleteNetworkFolder(service, folder!);
                      } else if (await confirmFavoriteDeletion(context, name) ==
                          true) {
                        await store?.deleteList(selectedId!);
                      }
                    }
                    if (action == 'order' && _sourceId == null) {
                      await _orderComics(
                        snapshot,
                        selectedId,
                        settings,
                        viewKey,
                      );
                    }
                    if (action == 'copy' && store != null && context.mounted) {
                      final copied = await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => CopyNetworkFavoritesDialog(
                          service: service!,
                          folder: folder!,
                          store: store,
                        ),
                      );
                      if (copied == true) _message('已复制为本地收藏');
                    }
                  }),
                  itemBuilder: (context) => [
                    if (service != null && ref.read(favoritesProvider) != null)
                      const PopupMenuItem(value: 'copy', child: Text('转换为本地')),
                    if (service == null ||
                        folder!.capabilities.contains('rename'))
                      const PopupMenuItem(value: 'rename', child: Text('重命名')),
                    if (service == null)
                      const PopupMenuItem(value: 'order', child: Text('自定义排序')),
                    if (service == null ||
                        folder!.capabilities.contains('delete'))
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          '删除文件夹',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      if (_searching)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _query,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: '搜索当前文件夹',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final selectedId = ref.watch(favoritesControllerProvider);
    final sources =
        ref.watch(networkFavoriteSourcesProvider).asData?.value ?? [];
    final source = sources.where((s) => s.id == _sourceId).firstOrNull;
    final network = source == null
        ? null
        : ref.watch(
            networkFavoriteFoldersProvider((
              source: source.id,
              revision: source.revision,
            )),
          );
    final networkData = network?.asData?.value;
    final folder = networkData?.service.hasFolders == false
        ? networkData?.folders.single
        : networkData?.folders.where((f) => f.id == _folderId).firstOrNull;
    final foldersOnly =
        _sourceId != null &&
        _folderId == null &&
        networkData?.service.hasFolders != false;
    final viewKey = 'local/${selectedId ?? 'all'}';
    final view = _sourceId == null
        ? ref.watch(favoriteViewProvider(viewKey))
        : null;
    final settings = view?.asData?.value ?? const FavoriteViewSettings();
    final browserKey = source == null || folder == null
        ? null
        : (source: source.id, revision: source.revision, folder: folder.id);
    final browser = browserKey == null
        ? null
        : ref.watch(networkFavoriteBrowserProvider(browserKey));
    final remoteContent = browser == null
        ? null
        : browser.pagination.error != null
        ? AsyncValue<NetworkBrowserState>.error(
            browser.pagination.error!,
            StackTrace.current,
          )
        : browser.pagination.loading
        ? const AsyncValue<NetworkBrowserState>.loading()
        : AsyncValue<NetworkBrowserState>.data(browser);
    final remote = browser?.items ?? <NetworkFavoriteComic>[];
    _networkPage = (browser?.pagination.index ?? 0) + 1;
    final content = ref.watch(readingContentProvider);
    return LibraryView(
      builder: (context, metadata) {
        final snapshot = metadata.favorites;
        final localFolder = snapshot.lists
            .where((l) => l.id == selectedId)
            .firstOrNull;
        final name = _sourceId == null
            ? localFolder?.name ?? '全部'
            : foldersOnly || networkData?.service.hasFolders == false
            ? source?.name ?? '网络收藏'
            : folder?.name ?? '网络收藏';
        final progress = {
          for (final entry in metadata.history) entry.identity.key: entry,
        };
        final query = _query.text.trim().toLowerCase();
        bool included(ComicSummary comic) =>
            settings.includes(progress[comic.identity.key]) &&
            (query.isEmpty || comic.title.toLowerCase().contains(query));
        final local = snapshot
            .inList(selectedId)
            .where((c) => included(snapshot.summary(c)))
            .toList();
        if (_sourceId == null) {
          final authors = settings.sort == FavoriteSort.author
              ? {
                  for (final comic in local)
                    comic.identity.key:
                        (ref
                                    .watch(favoriteSummaryProvider(comic))
                                    .asData
                                    ?.value ??
                                snapshot.summary(comic))
                            .authors
                            .map((name) => name.trim().toLowerCase())
                            .where((name) => name.isNotEmpty)
                            .join('、'),
                }
              : const <String, String>{};
          _sortLocal(local, settings, snapshot, selectedId, authors);
        }
        final entries = <ComicListEntry>[
          if (_sourceId == null)
            for (final comic in local)
              ComicListEntry(
                id: comic.identity.key,
                identity: comic.identity,
                title: comic.title,
                summary: snapshot.summary(comic),
                cover: _FavoriteCover(comic: comic),
                subtitle: _FavoriteTags(comic: comic),
                footer: _dateSource(
                  DateTime.fromMicrosecondsSinceEpoch(comic.addedAt),
                  _sourceName(comic.source),
                ),
                onOpen: () => _presentation.open(
                  context,
                  ref,
                  content.asData?.value,
                  comic.identity,
                  title: comic.title,
                  summary: snapshot.summary(comic),
                ),
              ),
          if (_sourceId != null)
            for (final comic in remote)
              ComicListEntry(
                id: comic.summary.identity.key,
                identity: comic.summary.identity,
                title: comic.summary.title,
                summary: comic.summary,
                cover: ComicThumbnail(
                  content: ref.watch(comicsProvider),
                  summary: comic.summary,
                ),
                subtitle: ComicTags(comic: comic.summary),
                footer: _dateSource(comic.addedAt, source?.name ?? _sourceId!),
                onOpen: () => _presentation.open(
                  context,
                  ref,
                  ref.read(comicsProvider),
                  comic.summary.identity,
                  title: comic.summary.title,
                  summary: comic.summary,
                ),
              ),
        ];
        final remoteError = _sourceId == null
            ? null
            : source == null
            ? '漫画源已禁用或不可用'
            : network?.error ??
                  remoteContent?.error ??
                  (networkData != null && !foldersOnly && folder == null
                      ? '网络收藏文件夹已不存在'
                      : null);
        final error =
            view?.error ??
            metadata.error ??
            (_sourceId == null ? content.error : remoteError);
        final drawer = FavoriteFolderDrawer(
          snapshot: snapshot,
          selectedId: selectedId,
          sourceId: _sourceId,
          sources: sources,
          onSelectLocal: (id) {
            setState(() {
              _sourceId = null;
              _folderId = null;
              _resetSearch();
            });
            _perform(
              () => ref.read(favoritesControllerProvider.notifier).select(id),
            );
          },
          onSelectNetwork: (source) => setState(() {
            _sourceId = source;
            _folderId = null;
            _resetSearch();
          }),
        );
        final header = _toolbar(
          name,
          viewKey,
          settings,
          snapshot,
          selectedId,
          service: networkData?.service,
          folder: folder,
          foldersOnly: foldersOnly,
        );
        final actions = [
          if (widget.onOpenSettings case final action?)
            MainPageActions(onOpenSettings: action),
        ];
        if (foldersOnly) {
          return AbsorbPointer(
            absorbing: _busy,
            child: Scaffold(
              drawer: drawer,
              drawerEnableOpenDragGesture: false,
              appBar: AppBar(
                automaticallyImplyLeading: false,
                title: const Text('收藏'),
                actions: actions,
              ),
              body: Column(
                children: [
                  header,
                  Expanded(
                    child: _networkFolderList(
                      networkData?.service,
                      networkData?.folders ?? [],
                      loading: network?.isLoading == true,
                      error: remoteError,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return AbsorbPointer(
          absorbing: _busy,
          child: ComicListPage(
            key: ValueKey(
              _sourceId == null
                  ? viewKey
                  : (source: _sourceId, folder: folder?.id, page: _networkPage),
            ),
            title: '收藏',
            entries: metadata.decorate(entries),
            drawer: drawer,
            header: header,
            onBack: networkData?.service.hasFolders == true && folder != null
                ? _showNetworkFolders
                : null,
            emptyText:
                _sourceId == null &&
                    (query.isNotEmpty || settings.states.length != 3)
                ? '没有符合条件的漫画'
                : '暂无收藏',
            actions: actions,
            bottomNavigationBar: _sourceId == null || folder == null
                ? null
                : ComicPaginationBar(
                    state:
                        browser?.pagination ??
                        const ComicPaginationState(loading: true),
                    onPrevious: () => ref
                        .read(
                          networkFavoriteBrowserProvider(browserKey!).notifier,
                        )
                        .previous(),
                    onNext: () => ref
                        .read(
                          networkFavoriteBrowserProvider(browserKey!).notifier,
                        )
                        .next(),
                    onJump: (page) => ref
                        .read(
                          networkFavoriteBrowserProvider(browserKey!).notifier,
                        )
                        .jumpTo(page),
                  ),
            loading:
                error == null &&
                (view?.isLoading == true ||
                    metadata.loading ||
                    (_sourceId == null
                        ? content.isLoading
                        : network?.isLoading == true ||
                              remoteContent?.isLoading == true)),
            error: error == null ? null : '无法加载收藏：$error',
            onRetry: () {
              if (_sourceId == null) {
                ref.invalidate(favoriteViewProvider(viewKey));
              }
              ref.invalidate(favoritesSnapshotProvider);
              ref.invalidate(historyEntriesProvider);
              ref.invalidate(readingContentProvider);
              if (browserKey != null && browser?.pagination.error != null) {
                ref
                    .read(networkFavoriteBrowserProvider(browserKey).notifier)
                    .retry();
              } else {
                _refreshNetwork();
              }
            },
            onRefresh: () async {
              ref.invalidate(favoriteSummaryProvider);
              ref.invalidate(favoritesSnapshotProvider);
              _refreshNetwork();
            },
            onAddToFavorites: metadata.addAction(context, entries),
            confirmDelete: false,
            canDelete:
                _sourceId == null ||
                folder?.capabilities.contains('remove') == true,
            onDelete: (ids) async {
              if (_sourceId == null) {
                await ref
                    .read(favoritesControllerProvider.notifier)
                    .remove(
                      local
                          .where((c) => ids.contains(c.identity.key))
                          .map((c) => c.identity),
                      listId: selectedId,
                    );
              } else {
                try {
                  if (networkData!.service.singleMembership) {
                    await openSingleFavoriteRemoval(
                      context,
                      networkData.service,
                      remote
                          .where((c) => ids.contains(c.summary.identity.key))
                          .map((c) => c.item)
                          .toList(),
                      [folder!],
                    );
                  } else {
                    await networkData.service.remove(
                      folder!,
                      remote
                          .where((c) => ids.contains(c.summary.identity.key))
                          .map((c) => c.summary.id)
                          .toList(),
                    );
                  }
                } finally {
                  if (mounted) _refreshNetwork();
                }
              }
            },
            deleteTitle: (_) => '取消收藏',
            deleteMessage: '',
          ),
        );
      },
    );
  }

  String _sourceName(String source) => source == 'local'
      ? 'Local'
      : ref
                .read(sourceCatalogProvider)
                ?.installed
                .where((s) => s.manifest.id == source)
                .firstOrNull
                ?.manifest
                .name ??
            source;
  Widget _dateSource(DateTime? date, String source) => ComicSourceFooter(
    name: source,
    metadata: date == null
        ? null
        : Text(
            date.toLocal().toIso8601String().substring(0, 10),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
  );

  void _sortLocal(
    List<FavoriteComic> comics,
    FavoriteViewSettings settings,
    FavoritesSnapshot snapshot,
    int? id,
    Map<String, String> authors,
  ) {
    if (settings.sort == FavoriteSort.custom && id != null) {
      final order = {
        for (final (index, key) in (snapshot.customOrders[id] ?? []).indexed)
          key: index,
      };
      comics.sort(
        (a, b) => (order[a.identity.key] ?? comics.length).compareTo(
          order[b.identity.key] ?? comics.length,
        ),
      );
      return;
    }
    final added = {
      for (final m in snapshot.memberships.where((m) => m.listId == id))
        ComicIdentity(m.source, m.comicId).key: m.addedAt,
    };
    comics.sort((a, b) {
      final int result;
      switch (settings.sort) {
        case FavoriteSort.titleAscending:
          result = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case FavoriteSort.titleDescending:
          result = b.title.toLowerCase().compareTo(a.title.toLowerCase());
        case FavoriteSort.author:
          final first = authors[a.identity.key] ?? '';
          final second = authors[b.identity.key] ?? '';
          result = first.isEmpty != second.isEmpty
              ? first.isEmpty
                    ? 1
                    : -1
              : first.compareTo(second);
        case FavoriteSort.oldest:
        case FavoriteSort.custom:
          result = (added[a.identity.key] ?? a.addedAt).compareTo(
            added[b.identity.key] ?? b.addedAt,
          );
        case FavoriteSort.newest:
          result = (added[b.identity.key] ?? b.addedAt).compareTo(
            added[a.identity.key] ?? a.addedAt,
          );
      }
      return result == 0 ? a.identity.key.compareTo(b.identity.key) : result;
    });
  }
}

class _FavoriteCover extends ConsumerWidget {
  const _FavoriteCover({required this.comic});
  final FavoriteComic comic;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(favoriteSummaryProvider(comic)).asData?.value;
    if (summary == null) return const ComicCover(loading: true);
    return ComicThumbnail(content: ref.watch(comicsProvider), summary: summary);
  }
}

class _FavoriteTags extends ConsumerWidget {
  const _FavoriteTags({required this.comic});
  final FavoriteComic comic;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(favoriteSummaryProvider(comic)).asData?.value;
    return summary == null
        ? const SizedBox.shrink()
        : ComicTags(comic: summary);
  }
}
