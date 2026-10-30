import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/favorites/favorites.dart';
import '../../models/sources/sources.dart' show CategorySource;
import '../shared/favorite_dialogs.dart';
import '../sources/source_settings_page.dart';
import '../sources/sources_page.dart';
import 'favorite_management.dart';
import 'favorites_controller.dart';

class FavoriteFolderDrawer extends ConsumerStatefulWidget {
  const FavoriteFolderDrawer({
    super.key,
    required this.snapshot,
    required this.selectedId,
    required this.sourceId,
    required this.folderId,
    required this.sources,
    required this.expanded,
    required this.onSelectLocal,
    required this.onSelectNetwork,
  });
  final FavoritesSnapshot snapshot;
  final int? selectedId;
  final String? sourceId;
  final String? folderId;
  final List<CategorySource> sources;
  final Set<String> expanded;
  final ValueChanged<int?> onSelectLocal;
  final void Function(String sourceId, String folderId) onSelectNetwork;
  @override
  ConsumerState<FavoriteFolderDrawer> createState() =>
      _FavoriteFolderDrawerState();
}

class _FavoriteFolderDrawerState extends ConsumerState<FavoriteFolderDrawer> {
  bool busy = false;
  void refresh() {
    ref.invalidate(networkFavoriteFoldersProvider);
    ref.invalidate(networkFavoriteComicsProvider);
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> orderLocal() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FavoriteOrderPage(
        title: '文件夹排序',
        items: {
          for (final list in widget.snapshot.lists) '${list.id}': list.name,
        },
        onSave: (ids) => ref
            .read(favoritesProvider)!
            .reorderLists(ids.map(int.parse).toList()),
      ),
    ),
  );

  Future<void> defaultLocal() async {
    final value = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('默认文件夹'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, -1),
            child: const Text('全部'),
          ),
          for (final list in widget.snapshot.lists)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, list.id),
              child: Text(list.name),
            ),
        ],
      ),
    );
    if (value != null && mounted) {
      await ref.read(favoritesProvider)?.setDefault(value == -1 ? null : value);
    }
  }

  Widget countBadge(int count) => Container(
    constraints: const BoxConstraints(minWidth: 28),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text('$count', textAlign: TextAlign.center),
  );

  Widget folderTile(
    String name,
    bool selected,
    VoidCallback onTap, {
    int? count,
    bool indent = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Ink(
      decoration: BoxDecoration(
        color: selected ? colors.primary.withValues(alpha: .08) : null,
        border: Border(
          left: BorderSide(
            width: 3,
            color: selected ? colors.primary : Colors.transparent,
          ),
        ),
      ),
      child: ListTile(
        contentPadding: EdgeInsets.only(left: indent ? 32 : 16, right: 12),
        title: Text(name),
        trailing: count == null ? null : countBadge(count),
        selected: selected,
        onTap: onTap,
      ),
    );
  }

  void selectLocal(int? id) {
    widget.onSelectLocal(id);
    Navigator.pop(context);
  }

  void selectNetwork(String source, String folder) {
    widget.onSelectNetwork(source, folder);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Drawer(
    width: MediaQuery.sizeOf(context).width * .79,
    child: SafeArea(
      child: AbsorbPointer(
        absorbing: busy,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 16),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '关闭文件夹',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: 12),
                  Text('文件夹', style: Theme.of(context).textTheme.headlineSmall),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.bookmark,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: const Text('本地'),
                    trailing: PopupMenuButton<String>(
                      tooltip: '本地文件夹菜单',
                      icon: const Icon(Icons.more_horiz),
                      onSelected: (action) => perform(() async {
                        switch (action) {
                          case 'create':
                            await showFavoriteListEditor(
                              context,
                              ref.read(favoritesProvider)!,
                            );
                          case 'order':
                            await orderLocal();
                          case 'default':
                            await defaultLocal();
                        }
                      }),
                      itemBuilder: (_) => [
                        if (ref.read(favoritesProvider) != null) ...[
                          const PopupMenuItem(
                            value: 'create',
                            child: Text('新建文件夹'),
                          ),
                          const PopupMenuItem(
                            value: 'order',
                            child: Text('文件夹排序'),
                          ),
                          const PopupMenuItem(
                            value: 'default',
                            child: Text('默认文件夹'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  folderTile(
                    '全部',
                    widget.sourceId == null && widget.selectedId == null,
                    () => selectLocal(null),
                    count: widget.snapshot.comics.length,
                  ),
                  for (final list in widget.snapshot.lists)
                    folderTile(
                      list.name,
                      widget.sourceId == null && widget.selectedId == list.id,
                      () => selectLocal(list.id),
                      count: widget.snapshot.inList(list.id).length,
                    ),
                  const Divider(height: 24),
                  ListTile(
                    leading: Icon(
                      Icons.cloud,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: const Text('网络'),
                    trailing: IconButton(
                      tooltip: '网络收藏设置',
                      icon: const Icon(Icons.settings),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SourcesPage(),
                        ),
                      ),
                    ),
                  ),
                  if (widget.sources.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('暂无支持网络收藏的漫画源'),
                    ),
                  for (final source in widget.sources) networkSource(source),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget networkSource(CategorySource source) {
    final key = (source: source.id, revision: source.revision);
    final data = widget.expanded.contains(source.id)
        ? ref.watch(networkFavoriteFoldersProvider(key))
        : null;
    return Column(
      children: [
        ListTile(
          title: Text(source.name),
          leading: Icon(
            widget.expanded.contains(source.id)
                ? Icons.expand_more
                : Icons.chevron_right,
          ),
          onTap: () => setState(() {
            if (!widget.expanded.add(source.id)) {
              widget.expanded.remove(source.id);
            }
          }),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: '${source.name}设置',
                icon: const Icon(Icons.settings_outlined, size: 20),
                onPressed: () => perform(() async {
                  final catalog = ref.read(sourceCatalogProvider)!;
                  final plugin = await catalog.load(source.id);
                  if (mounted) {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SourceSettingsPage(
                          catalog: catalog,
                          plugin: plugin,
                        ),
                      ),
                    );
                  }
                }),
              ),
              if (data?.asData?.value case final value?)
                PopupMenuButton<String>(
                  tooltip: '${source.name}菜单',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (action) => perform(() async {
                    switch (action) {
                      case 'create':
                        await editNetworkFolderName(context, value.service);
                      case 'order':
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FavoriteOrderPage(
                              title: '文件夹排序',
                              items: {
                                for (final f in value.folders) f.id: f.name,
                              },
                              onSave: value.service.reorderFolders,
                            ),
                          ),
                        );
                    }
                    if (mounted) refresh();
                  }),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'refresh', child: Text('刷新')),
                    if (value.service.canCreate)
                      const PopupMenuItem(
                        value: 'create',
                        child: Text('新建文件夹'),
                      ),
                    if (value.service.canReorderFolders)
                      const PopupMenuItem(value: 'order', child: Text('文件夹排序')),
                  ],
                ),
            ],
          ),
        ),
        if (widget.expanded.contains(source.id))
          if (data?.asData?.value case final value?)
            if (value.folders.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('暂无网络收藏文件夹'),
              )
            else
              for (final folder in value.folders)
                folderTile(
                  folder.name,
                  widget.sourceId == source.id && widget.folderId == folder.id,
                  () => selectNetwork(source.id, folder.id),
                  count: folder.count,
                  indent: true,
                )
          else if (data?.hasError == true)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text('无法加载：${data!.error}'),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(networkFavoriteFoldersProvider(key)),
                    child: const Text('重试'),
                  ),
                ],
              ),
            )
          else
            const LinearProgressIndicator(),
      ],
    );
  }
}
