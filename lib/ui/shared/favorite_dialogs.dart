import 'package:flutter/material.dart';

import '../../models/favorites.dart';

Future<int?> showFavoriteListEditor(
  BuildContext context,
  Favorites store, {
  FavoriteList? list,
}) => showDialog<int>(
  context: context,
  builder: (_) => _ListEditor(store: store, list: list),
);

class _ListEditor extends StatefulWidget {
  const _ListEditor({required this.store, this.list});
  final Favorites store;
  final FavoriteList? list;

  @override
  State<_ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends State<_ListEditor> {
  late final _name = TextEditingController(text: widget.list?.name);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final snapshot = await widget.store.load();
      final name = _name.text.trim();
      if (name.isEmpty) throw ArgumentError('列表名称不能为空');
      if (name == '全部收藏' ||
          snapshot.lists.any(
            (list) => list.name == name && list.id != widget.list?.id,
          )) {
        throw ArgumentError('列表名称已存在');
      }
      final int id;
      if (widget.list case final list?) {
        await widget.store.renameList(list.id, name);
        id = list.id;
      } else {
        id = await widget.store.createList(name);
      }
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (mounted) setState(() => _error = '保存失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.list == null ? '新建列表' : '重命名列表'),
      content: TextField(
        controller: _name,
        autofocus: true,
        enabled: !_saving,
        decoration: InputDecoration(labelText: '列表名称', errorText: _error),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存'),
        ),
      ],
    ),
  );
}

Future<bool> showAddToFavorites(
  BuildContext context,
  Favorites store,
  List<FavoriteItem> items,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _AddDialog(store: store, items: items),
    ) ??
    false;

Future<bool> showEditFavoriteLists(
  BuildContext context,
  Favorites store,
  FavoriteItem item,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _AddDialog(store: store, items: [item], editing: true),
    ) ??
    false;

class _AddDialog extends StatefulWidget {
  const _AddDialog({
    required this.store,
    required this.items,
    this.editing = false,
  });
  final Favorites store;
  final List<FavoriteItem> items;
  final bool editing;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  late final _stream = widget.store.watch();
  final _selected = <int>{};
  bool _initialized = false;
  bool _saving = false;
  String? _error;

  Future<void> _create() async {
    final id = await showFavoriteListEditor(context, widget.store);
    if (id != null && mounted) setState(() => _selected.add(id));
  }

  Future<void> _add(Set<int> ids) async {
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
      if (mounted) setState(() => _error = '添加失败：$error');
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
        child: AlertDialog(
          title: Row(
            children: [
              Expanded(child: Text(widget.editing ? '编辑收藏列表' : '添加到收藏')),
              IconButton(
                tooltip: '新建列表',
                onPressed: _saving ? null : _create,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snapshot.hasError)
                  Text('无法加载列表：${snapshot.error}')
                else if (!snapshot.hasData)
                  const CircularProgressIndicator()
                else if (lists.isEmpty)
                  const Text('请先新建列表')
                else
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final list in lists)
                            CheckboxListTile(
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
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_error != null) Text(_error!),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed:
                  _saving ||
                      !snapshot.hasData ||
                      snapshot.hasError ||
                      (!widget.editing && selected.isEmpty)
                  ? null
                  : () => _add(selected),
              child: Text(
                _saving
                    ? '保存中…'
                    : widget.editing
                    ? '保存'
                    : '添加',
              ),
            ),
          ],
        ),
      );
    },
  );
}
