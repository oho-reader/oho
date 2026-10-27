import 'package:flutter/material.dart';

import '../../local/catalog.dart';
import '../../preferences/reader.dart';
import '../../library/favorites.dart';
import '../../library/history.dart';
import '../widgets/comic_list.dart';
import '../widgets/comic_cover.dart';
import '../widgets/library_content.dart';
import '../widgets/favorite_dialogs.dart';
import '../widgets/library_metadata.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({
    super.key,
    required this.preferences,
    this.store,
    this.history,
    this.localComics,
  });

  final ReaderPreferences preferences;
  final Favorites? store;
  final History? history;
  final LocalCatalog? localComics;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  late Future<LibraryContent> _content = _loadContent();
  int? _listId;
  bool _initialized = false;
  int _retry = 0;

  Future<LibraryContent> _loadContent() => LibraryContent.load(
    localComics: widget.localComics,
    preferences: widget.preferences,
    history: widget.history,
  );

  Future<void> _manage(String action, int? id) async {
    final store = widget.store;
    if (store == null) return;
    try {
      switch (action) {
        case 'default':
          await store.setDefault(id);
        case 'delete':
          await store.deleteList(id!);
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
                  onPressed: widget.store == null
                      ? null
                      : () => showFavoriteListEditor(context, widget.store!),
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
        setState(() => _listId = id);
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
  Widget build(BuildContext context) => LibraryView(
    key: ValueKey(_retry),
    favorites: widget.store,
    history: widget.history,
    builder: (context, metadata) {
      final snapshot = metadata.favorites;
      if (!_initialized && !metadata.loading && metadata.error == null) {
        _listId = snapshot.defaultListId;
        _initialized = true;
      }
      if (!metadata.loading &&
          _listId != null &&
          !snapshot.lists.any((list) => list.id == _listId)) {
        _listId = null;
      }
      final selectedId = _listId;
      final name =
          snapshot.lists
              .where((list) => list.id == selectedId)
              .firstOrNull
              ?.name ??
          '全部收藏';
      final comics = snapshot.inList(selectedId);
      return FutureBuilder<LibraryContent>(
        future: _content,
        builder: (context, content) {
          final entries = [
            for (final comic in comics)
              ComicListEntry(
                id: comic.identity.key,
                identity: comic.identity,
                title: comic.title,
                cover:
                    content.data?.cover(comic.identity) ?? const ComicCover(),
                onOpen: () => content.data?.open(context, comic.identity),
              ),
          ];
          final error = metadata.error ?? content.error;
          return ComicListPage(
            key: ValueKey(selectedId),
            title: name,
            entries: metadata.decorate(entries),
            drawer: _drawer(snapshot, selectedId),
            emptyText: '暂无收藏',
            loading:
                error == null &&
                (metadata.loading ||
                    content.connectionState != ConnectionState.done),
            error: error == null ? null : '无法加载收藏：$error',
            onRetry: () => setState(() {
              _retry++;
              _content = _loadContent();
            }),
            onAddToFavorites: metadata.addAction(context, entries),
            confirmDelete: false,
            onDelete: (ids) async => widget.store?.remove(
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
    },
  );
}
