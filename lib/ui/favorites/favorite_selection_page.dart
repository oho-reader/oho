import 'package:flutter/material.dart';

import '../../models/favorites/favorites.dart';
import '../../services/source/catalog.dart';
import '../../services/favorites/network_favorites.dart';
import 'network_favorite_selection_page.dart';
import '../shared/favorite_dialogs.dart';

Future<bool> openAddToFavorites(
  BuildContext context,
  Favorites store,
  List<FavoriteItem> items, {
  SourceService? sources,
}) async {
  final source = items.map((item) => item.identity.source).toSet();
  if (sources != null &&
      source.length == 1 &&
      sources.model.favoriteSources.any((s) => s.id == source.single)) {
    final network = await chooseNetworkFavoriteDestination(context);
    if (network == null || !context.mounted) return false;
    if (network) {
      final plugin = await sources.load(source.single);
      if (!context.mounted) return false;
      return await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => NetworkFavoriteSelectionPage(
                service: NetworkFavorites(plugin),
                items: items,
              ),
            ),
          ) ??
          false;
    }
  }
  if (!context.mounted) return false;
  return await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => FavoriteSelectionPage(store: store, items: items),
        ),
      ) ??
      false;
}

Future<bool?> chooseNetworkFavoriteDestination(BuildContext context) =>
    showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.bookmark,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: const Text('本地收藏'),
              onTap: () => Navigator.pop(context, false),
            ),
            ListTile(
              leading: const Icon(Icons.cloud),
              title: const Text('网络收藏'),
              onTap: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    );

Future<bool> openEditFavoriteLists(
  BuildContext context,
  Favorites store,
  FavoriteItem item,
) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            FavoriteSelectionPage(store: store, items: [item], editing: true),
      ),
    ) ??
    false;

class FavoriteSelectionPage extends StatefulWidget {
  const FavoriteSelectionPage({
    super.key,
    required this.store,
    required this.items,
    this.editing = false,
  });

  final Favorites store;
  final List<FavoriteItem> items;
  final bool editing;

  @override
  State<FavoriteSelectionPage> createState() => _FavoriteSelectionPageState();
}

class _FavoriteSelectionPageState extends State<FavoriteSelectionPage> {
  late final _stream = widget.store.watch();
  final _selected = <int>{};
  bool _initialized = false;
  bool _saving = false;
  String? _error;

  Future<void> _create() async {
    final id = await showFavoriteListEditor(context, widget.store);
    if (id != null && mounted) setState(() => _selected.add(id));
  }

  Future<void> _save(Set<int> ids) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.editing) {
        await widget.store.setLists(widget.items.single, ids);
      } else {
        await widget.store.add(widget.items, ids);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = '保存失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<FavoritesSnapshot>(
    stream: _stream,
    builder: (context, snapshot) {
      if (!_initialized && snapshot.hasData) {
        _initialized = true;
        if (widget.editing) {
          final identity = widget.items.single.identity;
          _selected.addAll(
            snapshot.data!.memberships
                .where(
                  (m) =>
                      m.source == identity.source && m.comicId == identity.id,
                )
                .map((m) => m.listId),
          );
        }
      }
      final lists = snapshot.data?.lists ?? <FavoriteList>[];
      final selected = _selected.intersection(
        lists.map((list) => list.id).toSet(),
      );
      return PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.editing ? '编辑收藏列表' : '添加到收藏'),
            actions: [
              IconButton(
                tooltip: '新建列表',
                onPressed: _saving ? null : _create,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          body: Column(
            children: [
              if (_saving) const LinearProgressIndicator(),
              Expanded(
                child: snapshot.hasError
                    ? Center(child: Text('无法加载列表：${snapshot.error}'))
                    : !snapshot.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : lists.isEmpty
                    ? const Center(child: Text('暂无收藏列表'))
                    : ListView.builder(
                        itemCount: lists.length,
                        itemBuilder: (context, index) {
                          final list = lists[index];
                          return CheckboxListTile(
                            controlAffinity: ListTileControlAffinity.trailing,
                            title: Text(list.name),
                            value: selected.contains(list.id),
                            onChanged: _saving
                                ? null
                                : (value) => setState(() {
                                    if (value == true) {
                                      _selected.add(list.id);
                                    } else {
                                      _selected.remove(list.id);
                                    }
                                  }),
                          );
                        },
                      ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!),
                ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FilledButton(
                      onPressed:
                          _saving ||
                              !snapshot.hasData ||
                              snapshot.hasError ||
                              (!widget.editing && selected.isEmpty)
                          ? null
                          : () => _save(selected),
                      child: Text(widget.editing ? '保存' : '添加'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
