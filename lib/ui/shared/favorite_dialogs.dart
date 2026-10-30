import 'package:flutter/material.dart';

import '../../models/favorites/favorites.dart';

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
          name == '全部' ||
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
      title: Text(widget.list == null ? '新建文件夹' : '重命名文件夹'),
      content: TextField(
        controller: _name,
        autofocus: true,
        enabled: !_saving,
        decoration: InputDecoration(labelText: '文件夹名称', errorText: _error),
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
