import 'package:flutter/material.dart';

import '../../models/favorites/favorites.dart';
import '../../services/favorites/network_favorites.dart';
import 'favorite_management.dart';

class NetworkFavoriteSelectionPage extends StatefulWidget {
  const NetworkFavoriteSelectionPage({
    super.key,
    required this.service,
    required this.items,
    this.editing = false,
  });
  final NetworkFavorites service;
  final List<FavoriteItem> items;
  final bool editing;
  @override
  State<NetworkFavoriteSelectionPage> createState() =>
      _NetworkFavoriteSelectionPageState();
}

class _NetworkFavoriteSelectionPageState
    extends State<NetworkFavoriteSelectionPage> {
  List<NetworkFavoriteFolder> folders = [];
  final selected = <String>{};
  final initial = <String>{};
  bool loading = true;
  bool saving = false;
  bool ready = false;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      ready = false;
      error = null;
    });
    try {
      final result = await widget.service.folders();
      final membership = <String>{};
      if (widget.editing) {
        for (final folder in result) {
          final comics = await widget.service.comics(
            folder.id,
            cancelled: () => !mounted,
          );
          if (comics.any(
            (c) => c.summary.id == widget.items.single.identity.id,
          )) {
            membership.add(folder.id);
          }
        }
      }
      if (mounted) {
        setState(() {
          folders = result;
          ready = true;
          initial
            ..clear()
            ..addAll(membership);
          selected
            ..clear()
            ..addAll(membership);
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '无法加载网络收藏：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> create() async {
    final before = folders.map((f) => f.id).toSet();
    final name = await editNetworkFolderName(context, widget.service);
    if (name == null || !mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.service.folders();
      if (mounted) {
        setState(() {
          folders = result;
          selected.retainAll(result.map((f) => f.id));
          selected.addAll(
            result
                .where(
                  (f) =>
                      !before.contains(f.id) &&
                      f.name == name &&
                      f.capabilities.contains('add'),
                )
                .map((f) => f.id),
          );
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '无法刷新文件夹：$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    if (!ready || saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final ids = widget.items.map((item) => item.identity.id).toList();
      for (final folder in folders) {
        if (selected.contains(folder.id) && !initial.contains(folder.id)) {
          await widget.service.add(folder, ids);
          initial.add(
            folder.id,
          ); // Retry must not repeat already acknowledged operations.
        } else if (initial.contains(folder.id) &&
            !selected.contains(folder.id)) {
          await widget.service.remove(folder, ids);
          initial.remove(folder.id);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = '保存失败，已完成的远端操作不会回滚：$e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.editing ? '编辑网络收藏' : '添加到网络收藏'),
        actions: [
          if (widget.service.canCreate)
            IconButton(
              tooltip: '新建文件夹',
              icon: const Icon(Icons.add),
              onPressed: saving || loading || !ready ? null : create,
            ),
        ],
      ),
      body: Column(
        children: [
          if (loading || saving) const LinearProgressIndicator(),
          if (error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(error!)),
          if (!loading && folders.isEmpty)
            TextButton(onPressed: load, child: const Text('暂无文件夹，点击重试')),
          Expanded(
            child: ListView(
              children: [
                for (final folder in folders)
                  CheckboxListTile(
                    title: Text(folder.name),
                    value: selected.contains(folder.id),
                    subtitle:
                        !folder.capabilities.contains('add') &&
                            !folder.capabilities.contains('remove')
                        ? const Text('网站不支持手动修改成员')
                        : null,
                    onChanged:
                        saving ||
                            loading ||
                            (selected.contains(folder.id)
                                ? !folder.capabilities.contains('remove')
                                : !folder.capabilities.contains('add'))
                        ? null
                        : (value) => setState(() {
                            if (value == true) {
                              selected.add(folder.id);
                            } else {
                              selected.remove(folder.id);
                            }
                          }),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed:
                !ready ||
                    loading ||
                    saving ||
                    (!widget.editing && selected.isEmpty)
                ? null
                : save,
            child: Text(widget.editing ? '保存' : '添加'),
          ),
        ),
      ),
    ),
  );
}
