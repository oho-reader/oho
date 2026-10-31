import 'package:material_ui/material_ui.dart';

import '../../models/favorites/favorites.dart';
import 'folder_name_dialog.dart';

Future<int?> showFavoriteListEditor(
  BuildContext context,
  Favorites store, {
  FavoriteList? list,
}) => showDialog<int>(
  context: context,
  builder: (_) => FolderNameDialog<int>(
    initialName: list?.name,
    formatError: (error) => '保存失败：$error',
    onSave: (name) async {
      final snapshot = await store.load();
      if (name.isEmpty) throw ArgumentError('列表名称不能为空');
      if (name == '全部收藏' ||
          name == '全部' ||
          snapshot.lists.any(
            (item) => item.name == name && item.id != list?.id,
          )) {
        throw ArgumentError('列表名称已存在');
      }
      if (list != null) {
        await store.renameList(list.id, name);
        return list.id;
      }
      return store.createList(name);
    },
  ),
);
