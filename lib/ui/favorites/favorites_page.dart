import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/favorites/favorite_providers.dart';
import 'package:oho/ui/favorites/favorite_navigation.dart';
import 'package:oho/ui/backup/backup_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/ui/favorites/favorite_folder_drawer.dart';
import 'package:oho/ui/favorites/favorite_management.dart';
import 'package:oho/ui/favorites/favorites_view_model.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_pagination_bar.dart';
import 'package:oho/ui/favorites/favorite_folder_dialogs.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key, this.onOpenSettings});
  final VoidCallback? onOpenSettings;
  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  final _presentation = FavoriteNavigation();
  late final AppLog _log;

  @override
  void initState() {
    super.initState();
    _log = ref.read(appLogProvider);
  }

  final _query = TextEditingController();
  String? _sourceId;
  String? _folderId;
  int _networkPage = 1;
  bool _searching = false;
  bool _busy = false;
  bool _refreshingNetwork = false;
  String? _networkWriteError;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _resetSearch() {
    _networkWriteError = null;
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
    } catch (error, stack) {
      _log.failure(
        'favorites',
        'Update favorites failed',
        error,
        stack,
        sourceId: _sourceId,
      );
      _message('操作失败');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveView(String key, FavoriteViewSettings settings) async {
    await ref.read(favoritesViewModelProvider.notifier).saveView(key, settings);
    if (mounted) ref.invalidate(favoriteViewProvider(key));
  }

  Future<void> _refreshNetwork() async {
    final sourceId = _sourceId;
    if (sourceId == null || _refreshingNetwork) return;
    final sources =
        ref.read(networkFavoriteSourcesProvider).asData?.value ?? [];
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) return;
    final folderKey = (source: source.id, revision: source.revision);
    final foldersProvider = networkFavoriteFoldersProvider(folderKey);
    final data = ref.read(foldersProvider).value;
    final folder = data?.service.hasFolders == false
        ? data?.folders.single
        : data?.folders.where((f) => f.id == _folderId).firstOrNull;
    final browserKey = folder == null
        ? null
        : (source: source.id, revision: source.revision, folder: folder.id);
    setState(() {
      _refreshingNetwork = true;
      _networkWriteError = null;
    });
    try {
      final service =
          data?.service ??
          ref.read(networkFavoriteServiceProvider(folderKey)).value;
      service?.refreshListHeads();
      final refreshComics = browserKey == null
          ? Future<void>.value()
          : ref
                .read(networkFavoriteBrowserProvider(browserKey).notifier)
                .refresh();
      await Future.wait([refreshComics, ref.refresh(foldersProvider.future)]);
      if (!mounted) return;
      final error = browserKey == null
          ? null
          : ref
                .read(networkFavoriteBrowserProvider(browserKey))
                .pagination
                .error;
      if (error != null) _message('刷新失败：$error');
    } catch (error, stack) {
      _log.failure(
        'favorites',
        'Refresh favorites failed',
        error,
        stack,
        sourceId: sourceId,
      );
      _message('刷新失败：$error');
    } finally {
      if (mounted) setState(() => _refreshingNetwork = false);
    }
  }

  void _showNetworkFolders() => setState(() {
    _folderId = null;
    _resetSearch();
  });

  Future<void> _deleteNetworkFolder(
    SourceFavoritesRepository service,
    NetworkFavoriteFolder folder,
  ) async {
    if (await confirmFavoriteDeletion(context, folder.name, remote: true) !=
        true) {
      return;
    }
    await ref
        .read(favoritesViewModelProvider.notifier)
        .deleteNetworkFolder(service, folder);
    if (!mounted) return;
    if (_folderId == folder.id) _showNetworkFolders();
    _refreshNetwork();
  }

  Widget _networkFolderList(
    SourceFavoritesRepository? service,
    List<NetworkFavoriteFolder> folders, {
    required bool loading,
    Object? error,
  }) {
    if (error != null) {
      return PageError(message: '无法加载收藏：$error', onRetry: _refreshNetwork);
    }
    if (loading || service == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _refreshNetwork,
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
    if (id == null) return;
    final comics = {
      for (final c in snapshot.inList(id)) c.identity.key: snapshot.summary(c),
    };
    final items = {
      for (final key in snapshot.customOrders[id] ?? comics.keys.toList())
        if (comics.containsKey(key)) key: comics[key]!.title,
    };
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FavoriteOrderPage(
          title: '漫画自定义排序',
          items: items,
          itemBuilder: (key, handle) => Consumer(
            builder: (context, ref, _) => ComicListItem(
              entry: ComicListEntry(
                id: key,
                title: items[key]!,
                cover: ComicThumbnail(
                  content: ref.watch(comicRepositoryProvider),
                  summary: comics[key]!,
                ),
                onOpen: null,
                showSubtitle: false,
                showTags: false,
              ),
              trailing: handle,
            ),
          ),
          onSave: (keys) async {
            await ref
                .read(favoritesViewModelProvider.notifier)
                .reorderComics(id, keys);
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
    SourceFavoritesRepository? service,
    NetworkFavoriteFolder? folder,
    bool foldersOnly = false,
    Widget? selectionToolbar,
  }) => Column(
    children: [
      selectionToolbar ??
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
                        final value = await showFavoriteFilters(
                          context,
                          settings,
                        );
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
                      (selectedId != null && _sourceId == null ||
                          folder != null))
                    PopupMenuButton<String>(
                      tooltip: '文件夹菜单',
                      icon: const Icon(Icons.more_horiz),
                      onSelected: (action) => _perform(() async {
                        final store = ref.read(favoritesRepositoryProvider);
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
                          } else if (await confirmFavoriteDeletion(
                                context,
                                name,
                              ) ==
                              true) {
                            await ref
                                .read(favoritesViewModelProvider.notifier)
                                .deleteList(selectedId!);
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
                        if (action == 'copy' &&
                            store != null &&
                            context.mounted) {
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
                        if (service != null &&
                            ref.read(favoritesRepositoryProvider) != null)
                          const PopupMenuItem(
                            value: 'copy',
                            child: Text('转换为本地'),
                          ),
                        if (service == null ||
                            folder!.capabilities.contains('rename'))
                          const PopupMenuItem(
                            value: 'rename',
                            child: Text('重命名'),
                          ),
                        if (service == null)
                          const PopupMenuItem(
                            value: 'order',
                            child: Text('自定义排序'),
                          ),
                        if (service == null ||
                            folder!.capabilities.contains('delete'))
                          const PopupMenuItem(
                            value: 'delete',
                            child: DestructiveMenuLabel('删除文件夹'),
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
    final selectedId = ref.watch(favoritesViewModelProvider);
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
    final networkData = network?.value;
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
        : browser.pagination.error != null && browser.pagination.current == null
        ? AsyncValue<NetworkBrowserState>.error(
            browser.pagination.error!,
            StackTrace.current,
          )
        : browser.pagination.loading && browser.pagination.current == null
        ? const AsyncValue<NetworkBrowserState>.loading()
        : AsyncValue<NetworkBrowserState>.data(browser);
    final remote = browser?.items ?? <NetworkFavoriteComic>[];
    _networkPage = (browser?.pagination.index ?? 0) + 1;
    final content = ref.watch(readingContentProvider);
    return Consumer(
      builder: (context, ref, _) {
        final snapshot = ref.watch(comicAnnotationsProvider).favorites;
        final sourceNames = ref.watch(sourceNamesProvider);
        final localFolder = snapshot.lists
            .where((l) => l.id == selectedId)
            .firstOrNull;
        final name = _sourceId == null
            ? localFolder?.name ?? '全部'
            : foldersOnly || networkData?.service.hasFolders == false
            ? source?.name ?? '网络收藏'
            : folder?.name ?? '网络收藏';
        final local = ref
            .read(favoritesViewModelProvider.notifier)
            .visibleComics(
              snapshot,
              selectedId,
              settings,
              ref.watch(comicAnnotationsProvider).history,
              _query.text,
              sort: _sourceId == null,
            );
        final entries = <ComicListEntry>[
          if (_sourceId == null)
            for (final comic in local)
              ComicListEntry(
                id: comic.identity.key,
                identity: comic.identity,
                title: comic.title,
                summary: snapshot.summary(comic),
                cover: ComicThumbnail(
                  content: ref.watch(comicRepositoryProvider),
                  summary: snapshot.summary(comic),
                ),
                footer: _dateText(
                  DateTime.fromMicrosecondsSinceEpoch(comic.addedAt),
                ),
                badge: sourceNames[comic.source] ?? comic.source,
                onOpen: () =>
                    _presentation.open(context, ref, snapshot.summary(comic)),
              ),
          if (_sourceId != null)
            for (final comic in remote)
              ComicListEntry(
                id: comic.key,
                identity: comic.summary.identity,
                title: comic.summary.title,
                summary: comic.summary,
                cover: ComicThumbnail(
                  content: ref.watch(comicRepositoryProvider),
                  summary: comic.summary,
                ),
                scene: ComicListScene.source,
                onOpen: () => _presentation.open(context, ref, comic.summary),
              ),
        ];
        final remoteError = _sourceId == null
            ? null
            : source == null
            ? '漫画源已禁用或不可用'
            : _networkWriteError ??
                  (networkData == null ? network?.error : null) ??
                  remoteContent?.error ??
                  (networkData != null && !foldersOnly && folder == null
                      ? '网络收藏文件夹已不存在'
                      : null);
        final error =
            view?.error ??
            ref.watch(comicAnnotationsProvider).error ??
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
              () => ref.read(favoritesViewModelProvider.notifier).select(id),
            );
          },
          onSelectNetwork: (source) => setState(() {
            _sourceId = source;
            _folderId = null;
            _resetSearch();
          }),
        );
        Widget header([Widget? selectionToolbar]) => _toolbar(
          name,
          viewKey,
          settings,
          snapshot,
          selectedId,
          service: networkData?.service,
          folder: folder,
          foldersOnly: foldersOnly,
          selectionToolbar: selectionToolbar,
        );
        final actions = [
          if (_sourceId != null)
            IconButton(
              tooltip: '刷新',
              icon: const Icon(Icons.refresh),
              onPressed: _refreshingNetwork ? null : _refreshNetwork,
            ),
          if (_sourceId == null)
            IconButton(
              tooltip: '收藏导入导出',
              icon: const Icon(Icons.import_export),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => BackupPage(
                    favoritesOnly: true,
                    listIds: selectedId == null ? null : {selectedId},
                  ),
                ),
              ),
            ),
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
                  header(),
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
            onFailure: (action, error, stack) =>
                _log.failure('favorites', action, error, stack),
            key: ValueKey(
              _sourceId == null
                  ? viewKey
                  : (
                      source: _sourceId,
                      folder: folder?.id,
                      page: _networkPage,
                      generation: browser?.pagination.generation ?? 0,
                    ),
            ),
            title: '收藏',
            showSelectionAction: true,
            onEntryLongPress: (id, position) => _presentation.open(
              context,
              ref,
              entries.firstWhere((entry) => entry.id == id).summary!,
              showActions: true,
              position: position,
            ),
            entries: ref
                .watch(comicDisplayProvider)
                .prepare(ref.watch(comicAnnotationsProvider).decorate(entries)),
            drawer: drawer,
            header: header(),
            selectionHeaderBuilder: (toolbar) => header(toolbar),
            onBack: networkData?.service.hasFolders == true && folder != null
                ? _showNetworkFolders
                : null,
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
                    onSeek: (request) => ref
                        .read(
                          networkFavoriteBrowserProvider(browserKey!).notifier,
                        )
                        .seek(request),
                  ),
            loading:
                error == null &&
                (view?.isLoading == true ||
                    ref.watch(comicAnnotationsProvider).loading ||
                    (_sourceId == null
                        ? content.isLoading
                        : (networkData == null && network?.isLoading == true) ||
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
              if (_sourceId == null) {
                ref.invalidate(favoritesSnapshotProvider);
              } else {
                await _refreshNetwork();
              }
            },
            onAddToFavorites: favoriteAddAction(context, ref, entries),
            onExport: _sourceId != null
                ? null
                : (ids) => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          BackupPage(favoritesOnly: true, comicKeys: ids),
                    ),
                  ),
            onRefreshInformation: (comic) async {
              await ref.read(refreshComicInformationProvider)(comic);
            },
            confirmDelete: false,
            canDelete:
                _sourceId == null ||
                folder?.capabilities.contains('remove') == true,
            onDelete: (ids) async {
              if (_sourceId == null) {
                await ref
                    .read(favoritesViewModelProvider.notifier)
                    .remove(
                      local
                          .where((c) => ids.contains(c.identity.key))
                          .map((c) => c.identity),
                      listId: selectedId,
                    );
              } else {
                try {
                  await networkData!.service.removeEntries(
                    folder!,
                    remote.where((comic) => ids.contains(comic.key)).toList(),
                  );
                  if (mounted) await _refreshNetwork();
                } catch (error, stack) {
                  _log.failure(
                    'favorites',
                    'Remove network favorite failed',
                    error,
                    stack,
                    sourceId: _sourceId,
                  );
                  if (mounted) {
                    setState(() => _networkWriteError = '收藏操作失败或结果未确认，请刷新后重试');
                  }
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

  String? _dateText(DateTime? date) =>
      date?.toLocal().toIso8601String().substring(0, 10);
}
