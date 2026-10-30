import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../models/favorites/favorites.dart';
import '../../models/favorites/view_settings.dart';
import '../../models/history/history.dart';
import '../../services/favorites/network_favorites.dart';
import '../history/history_controller.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/comic_tags.dart';
import '../shared/content_controller.dart';
import '../shared/favorite_dialogs.dart';
import '../shared/library_content.dart';
import '../shared/library_metadata.dart';
import '../shared/main_page_actions.dart';
import 'favorite_folder_drawer.dart';
import 'favorite_management.dart';
import 'favorites_controller.dart';

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key, this.onOpenSettings});
  final VoidCallback? onOpenSettings;
  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  final _presentation = LibraryContent();
  final _query = TextEditingController();
  final _expanded = <String>{};
  String? _sourceId;
  String? _folderId;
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
  }

  Future<void> _orderComics(
    FavoritesSnapshot snapshot,
    int? id,
    FavoriteViewSettings settings,
    String viewKey, {
    NetworkFavorites? service,
    NetworkFavoriteFolder? folder,
    List<NetworkFavoriteComic> remote = const [],
  }) async {
    final items = <String, String>{};
    if (service != null && folder != null) {
      for (final comic in remote) {
        items[comic.summary.id] = comic.summary.title;
      }
    } else if (id != null) {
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
            if (service != null && folder != null) {
              await service.reorderComics(folder, keys);
            } else {
              await ref.read(favoritesProvider)!.reorderComics(id!, keys);
            }
            await _saveView(
              viewKey,
              settings.copyWith(sort: FavoriteSort.custom),
            );
            if (mounted && service != null) _refreshNetwork();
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
    List<NetworkFavoriteComic> remote = const [],
  }) => Column(
    children: [
      Builder(
        builder: (context) => IconTheme(
          data: IconThemeData(color: Theme.of(context).colorScheme.primary),
          child: Row(
            children: [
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
              IconButton(
                tooltip: settings.grid ? '切换列表' : '切换网格',
                icon: Icon(settings.grid ? Icons.view_list : Icons.grid_view),
                onPressed: () => _perform(
                  () => _saveView(
                    viewKey,
                    settings.copyWith(grid: !settings.grid),
                  ),
                ),
              ),
              IconButton(
                tooltip: '筛选与排序',
                icon: const Icon(Icons.filter_list),
                onPressed: () => _perform(() async {
                  final value = await showFavoriteFilters(
                    context,
                    settings,
                    remote: folder,
                    allowCustom: service == null
                        ? selectedId != null
                        : folder?.capabilities.contains('reorder') == true,
                  );
                  if (value == null || !mounted) return;
                  await _saveView(viewKey, value);
                  if (value.sort == FavoriteSort.custom &&
                      settings.sort != FavoriteSort.custom &&
                      mounted) {
                    await _orderComics(
                      snapshot,
                      selectedId,
                      value,
                      viewKey,
                      service: service,
                      folder: folder,
                      remote: remote,
                    );
                  }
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
              if (selectedId != null && _sourceId == null || folder != null)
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
                      if (await confirmFavoriteDeletion(
                            context,
                            name,
                            remote: service != null,
                          ) !=
                          true) {
                        return;
                      }
                      if (service != null) {
                        await service.delete(folder!);
                        if (mounted) {
                          setState(() {
                            _sourceId = null;
                            _folderId = null;
                            _resetSearch();
                          });
                        }
                        _refreshNetwork();
                      } else {
                        await store?.deleteList(selectedId!);
                      }
                    }
                    if (action == 'order') {
                      await _orderComics(
                        snapshot,
                        selectedId,
                        settings,
                        viewKey,
                        service: service,
                        folder: folder,
                        remote: remote,
                      );
                    }
                    if (action == 'copy' && store != null && context.mounted) {
                      final copied = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => CopyNetworkFavoritesPage(
                            service: service!,
                            folder: folder!,
                            store: store,
                          ),
                        ),
                      );
                      if (copied == true) _message('已复制为本地收藏');
                    }
                  }),
                  itemBuilder: (_) => [
                    if (service == null ||
                        folder!.capabilities.contains('rename'))
                      const PopupMenuItem(value: 'rename', child: Text('重命名')),
                    if (service == null ||
                        folder!.capabilities.contains('delete'))
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('删除文件夹'),
                      ),
                    if (service == null ||
                        folder!.capabilities.contains('reorder'))
                      const PopupMenuItem(
                        value: 'order',
                        child: Text('漫画自定义排序'),
                      ),
                    if (service != null && ref.read(favoritesProvider) != null)
                      const PopupMenuItem(value: 'copy', child: Text('转换为本地')),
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
    final folder = networkData?.folders
        .where((f) => f.id == _folderId)
        .firstOrNull;
    final viewKey = _sourceId == null
        ? 'local/${selectedId ?? 'all'}'
        : 'network/$_sourceId/$_folderId';
    final view = ref.watch(favoriteViewProvider(viewKey));
    final settings = view.asData?.value ?? const FavoriteViewSettings();
    final remoteSort =
        folder?.sorts.containsKey(settings.remoteSort) == true &&
            settings.sort != FavoriteSort.custom
        ? settings.remoteSort
        : null;
    final remoteContent = source == null || folder == null
        ? null
        : ref.watch(
            networkFavoriteComicsProvider((
              source: source.id,
              revision: source.revision,
              folder: folder.id,
              sort: remoteSort,
            )),
          );
    final remote = remoteContent?.asData?.value ?? [];
    final content = ref.watch(readingContentProvider);
    return LibraryView(
      builder: (context, metadata) {
        final snapshot = metadata.favorites;
        final localFolder = snapshot.lists
            .where((l) => l.id == selectedId)
            .firstOrNull;
        final name = _sourceId == null
            ? localFolder?.name ?? '全部'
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
          _sortLocal(local, settings, snapshot, selectedId, progress);
        }
        final entries = <ComicListEntry>[
          if (_sourceId == null)
            for (final comic in local)
              ComicListEntry(
                id: comic.identity.key,
                identity: comic.identity,
                isFavorite: true,
                title: comic.title,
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
                ),
              ),
          if (_sourceId != null)
            for (final comic in remote.where((c) => included(c.summary)))
              ComicListEntry(
                id: comic.summary.identity.key,
                identity: comic.summary.identity,
                isFavorite: true,
                title: comic.summary.title,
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
                ),
              ),
        ];
        final remoteError = _sourceId == null
            ? null
            : source == null
            ? '漫画源已禁用或不可用'
            : network?.error ??
                  remoteContent?.error ??
                  (networkData != null && folder == null
                      ? '网络收藏文件夹已不存在'
                      : null);
        final error =
            view.error ??
            metadata.error ??
            (_sourceId == null ? content.error : remoteError);
        return AbsorbPointer(
          absorbing: _busy,
          child: ComicListPage(
            key: ValueKey('$viewKey/${settings.grid}'),
            title: '收藏',
            entries: metadata.decorate(entries),
            drawer: FavoriteFolderDrawer(
              snapshot: snapshot,
              selectedId: selectedId,
              sourceId: _sourceId,
              folderId: _folderId,
              sources: sources,
              expanded: _expanded,
              onSelectLocal: (id) {
                setState(() {
                  _sourceId = null;
                  _folderId = null;
                  _resetSearch();
                });
                ref.read(favoritesControllerProvider.notifier).select(id);
              },
              onSelectNetwork: (source, folder) => setState(() {
                _sourceId = source;
                _folderId = folder;
                _resetSearch();
              }),
            ),
            header: _toolbar(
              name,
              viewKey,
              settings,
              snapshot,
              selectedId,
              service: networkData?.service,
              folder: folder,
              remote: remote,
            ),
            grid: settings.grid,
            showSelectionAction: false,
            emptyText: query.isNotEmpty || settings.states.length != 3
                ? '没有符合条件的漫画'
                : '暂无收藏',
            actions: [
              if (widget.onOpenSettings case final action?)
                MainPageActions(onOpenSettings: action),
            ],
            loading:
                error == null &&
                (view.isLoading ||
                    metadata.loading ||
                    (_sourceId == null
                        ? content.isLoading
                        : network?.isLoading == true ||
                              remoteContent?.isLoading == true)),
            error: error == null ? null : '无法加载收藏：$error',
            onRetry: () {
              ref.invalidate(favoriteViewProvider(viewKey));
              ref.invalidate(favoritesSnapshotProvider);
              ref.invalidate(historyEntriesProvider);
              ref.invalidate(readingContentProvider);
              _refreshNetwork();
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
                  await networkData!.service.remove(
                    folder!,
                    remote
                        .where((c) => ids.contains(c.summary.identity.key))
                        .map((c) => c.summary.id)
                        .toList(),
                  );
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
      ? '本地'
      : ref
                .read(sourceCatalogProvider)
                ?.installed
                .where((s) => s.manifest.id == source)
                .firstOrNull
                ?.manifest
                .name ??
            source;
  Widget _dateSource(DateTime? date, String source) => Text(
    '${date == null ? '' : '${date.toLocal().toIso8601String().substring(0, 10)} | '}$source',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodySmall,
  );

  void _sortLocal(
    List<FavoriteComic> comics,
    FavoriteViewSettings settings,
    FavoritesSnapshot snapshot,
    int? id,
    Map<String, HistoryEntry> progress,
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
        case FavoriteSort.title:
          result = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        case FavoriteSort.lastRead:
          result =
              (progress[a.identity.key]?.lastReadAt.microsecondsSinceEpoch ?? 0)
                  .compareTo(
                    progress[b.identity.key]
                            ?.lastReadAt
                            .microsecondsSinceEpoch ??
                        0,
                  );
        default:
          result = (added[a.identity.key] ?? a.addedAt).compareTo(
            added[b.identity.key] ?? b.addedAt,
          );
      }
      return result == 0
          ? a.identity.key.compareTo(b.identity.key)
          : settings.ascending
          ? result
          : -result;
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
