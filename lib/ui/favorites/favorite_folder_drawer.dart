import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/favorites/favorites.dart';
import '../../models/sources/sources.dart' show CategorySource;
import '../shared/favorite_dialogs.dart';
import '../sources/sources_page.dart';
import 'favorite_management.dart';

class FavoriteFolderDrawer extends ConsumerStatefulWidget {
  const FavoriteFolderDrawer({
    super.key,
    required this.snapshot,
    required this.selectedId,
    required this.sourceId,
    required this.sources,
    required this.onSelectLocal,
    required this.onSelectNetwork,
  });
  final FavoritesSnapshot snapshot;
  final int? selectedId;
  final String? sourceId;
  final List<CategorySource> sources;
  final ValueChanged<int?> onSelectLocal;
  final ValueChanged<String> onSelectNetwork;
  @override
  ConsumerState<FavoriteFolderDrawer> createState() =>
      _FavoriteFolderDrawerState();
}

class _FavoriteFolderDrawerState extends ConsumerState<FavoriteFolderDrawer> {
  bool busy = false;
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
        contentPadding: const EdgeInsets.only(left: 16, right: 12),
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

  void selectNetwork(String source) {
    widget.onSelectNetwork(source);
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
                    contentPadding: const EdgeInsets.only(left: 16, right: 2),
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
                    contentPadding: const EdgeInsets.only(left: 16, right: 2),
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

  Widget networkSource(CategorySource source) => folderTile(
    source.name,
    widget.sourceId == source.id,
    () => selectNetwork(source.id),
  );
}
