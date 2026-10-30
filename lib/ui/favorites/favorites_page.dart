import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/favorites/favorites.dart';
import '../history/history_controller.dart';
import '../local/local_controller.dart';
import '../shared/comic_list.dart';
import '../shared/content_controller.dart';
import '../shared/library_content.dart';
import '../shared/favorite_dialogs.dart';
import '../shared/library_metadata.dart';
import '../shared/main_page_actions.dart';
import 'favorites_controller.dart';

class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  final _presentation = LibraryContent();

  Future<void> _manage(String action, int? id) async {
    final store = ref.read(favoritesProvider);
    if (store == null) return;
    final controller = ref.read(favoritesControllerProvider.notifier);
    try {
      switch (action) {
        case 'default':
          await controller.setDefault(id);
        case 'delete':
          await controller.deleteList(id!);
        case 'rename':
          final snapshot = await store.load();
          final list = snapshot.lists
              .where((list) => list.id == id)
              .firstOrNull;
          if (list != null && mounted) {
            await showFavoriteListEditor(context, store, list: list);
          }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    }
  }

  Widget _drawer(FavoritesSnapshot snapshot, int? selectedId) => Drawer(
    child: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                const Expanded(child: Text('收藏列表')),
                IconButton(
                  tooltip: '新建列表',
                  onPressed: ref.read(favoritesProvider) == null
                      ? null
                      : () => showFavoriteListEditor(
                          context,
                          ref.read(favoritesProvider)!,
                        ),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                _listTile('全部收藏', null, selectedId, snapshot),
                for (final list in snapshot.lists)
                  _listTile(list.name, list.id, selectedId, snapshot),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _listTile(
    String name,
    int? id,
    int? selectedId,
    FavoritesSnapshot snapshot,
  ) => Builder(
    builder: (context) => ListTile(
      title: Text(name),
      subtitle: snapshot.defaultListId == id ? const Text('默认') : null,
      selected: selectedId == id,
      onTap: () {
        ref.read(favoritesControllerProvider.notifier).select(id);
        Navigator.pop(context);
      },
      trailing: PopupMenuButton<String>(
        tooltip: '$name菜单',
        icon: const Icon(Icons.more_vert),
        onSelected: (action) => _manage(action, id),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'default', child: Text('设为默认')),
          if (id != null) ...[
            const PopupMenuItem(value: 'rename', child: Text('重命名')),
            const PopupMenuItem(value: 'delete', child: Text('删除列表')),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final selectedId = ref.watch(favoritesControllerProvider);
    final content = ref.watch(readingContentProvider);
    return LibraryView(
      builder: (context, metadata) {
        final snapshot = metadata.favorites;
        final name =
            snapshot.lists
                .where((list) => list.id == selectedId)
                .firstOrNull
                ?.name ??
            '全部收藏';
        final comics = snapshot.inList(selectedId);
        final resolved = content.asData?.value;
        final entries = [
          for (final comic in comics)
            ComicListEntry(
              id: comic.identity.key,
              identity: comic.identity,
              title: comic.title,
              cover: _presentation.cover(resolved, comic.identity),
              onOpen: () => _presentation.open(
                context,
                ref,
                resolved,
                comic.identity,
                title: comic.title,
              ),
            ),
        ];
        final error = metadata.error ?? content.error;
        return ComicListPage(
          key: ValueKey(selectedId),
          title: name,
          entries: metadata.decorate(entries),
          drawer: _drawer(snapshot, selectedId),
          emptyText: '暂无收藏',
          actions: [
            if (widget.onOpenSettings case final onOpenSettings?)
              MainPageActions(onOpenSettings: onOpenSettings),
          ],
          loading: error == null && (metadata.loading || content.isLoading),
          error: error == null ? null : '无法加载收藏：$error',
          onRetry: () {
            ref.invalidate(favoritesSnapshotProvider);
            ref.invalidate(historyEntriesProvider);
            ref.invalidate(localComicsProvider);
            ref.invalidate(readingContentProvider);
          },
          onAddToFavorites: metadata.addAction(context, entries),
          confirmDelete: false,
          onDelete: (ids) => ref
              .read(favoritesControllerProvider.notifier)
              .remove(
                comics
                    .where((comic) => ids.contains(comic.identity.key))
                    .map((comic) => comic.identity),
                listId: selectedId,
              ),
          deleteTitle: (_) => '取消收藏',
          deleteMessage: '',
        );
      },
    );
  }
}
