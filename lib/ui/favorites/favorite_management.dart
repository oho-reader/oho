import 'package:flutter/material.dart';

import '../../models/favorites/favorites.dart';
import '../../models/favorites/view_settings.dart';
import '../../services/favorites/network_favorites.dart';

Future<bool?> confirmFavoriteDeletion(
  BuildContext context,
  String name, {
  bool remote = false,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text('删除“$name”？'),
    content: Text(
      remote
          ? '将删除网站上的收藏文件夹，不会删除漫画内容。'
          : '移除此文件夹的收藏归属，不影响其他文件夹和阅读历史。仅属于此文件夹的漫画将退出收藏。',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('删除'),
      ),
    ],
  ),
);

Future<String?> editNetworkFolderName(
  BuildContext context,
  NetworkFavorites service, {
  NetworkFavoriteFolder? folder,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NetworkNameEditor(service: service, folder: folder),
);

class _NetworkNameEditor extends StatefulWidget {
  const _NetworkNameEditor({required this.service, this.folder});
  final NetworkFavorites service;
  final NetworkFavoriteFolder? folder;
  @override
  State<_NetworkNameEditor> createState() => _NetworkNameEditorState();
}

class _NetworkNameEditorState extends State<_NetworkNameEditor> {
  late final input = TextEditingController(text: widget.folder?.name);
  bool busy = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    final name = input.text.trim();
    if (name.isEmpty) {
      setState(() => error = '名称不能为空');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.folder case final folder?) {
        await widget.service.rename(folder, name);
      } else {
        await widget.service.create(name);
      }
      if (mounted) Navigator.pop(context, name);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.folder == null ? '新建文件夹' : '重命名文件夹'),
      content: TextField(
        controller: input,
        autofocus: true,
        enabled: !busy,
        decoration: InputDecoration(labelText: '文件夹名称', errorText: error),
        onSubmitted: (_) => save(),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(busy ? '保存中…' : '保存'),
        ),
      ],
    ),
  );
}

class FavoriteOrderPage extends StatefulWidget {
  const FavoriteOrderPage({
    super.key,
    required this.title,
    required this.items,
    required this.onSave,
  });
  final String title;
  final Map<String, String> items;
  final Future<void> Function(List<String>) onSave;
  @override
  State<FavoriteOrderPage> createState() => _FavoriteOrderPageState();
}

class _FavoriteOrderPageState extends State<FavoriteOrderPage> {
  late final order = widget.items.keys.toList();
  bool busy = false;
  String? error;
  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onSave(order);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(onPressed: busy ? null : save, child: const Text('保存')),
        ],
      ),
      body: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(error!)),
          Expanded(
            child: AbsorbPointer(
              absorbing: busy,
              child: ReorderableListView.builder(
                padding: const EdgeInsets.all(16),
                buildDefaultDragHandles: false,
                itemCount: order.length,
                onReorderItem: (oldIndex, newIndex) => setState(() {
                  final item = order.removeAt(oldIndex);
                  order.insert(newIndex, item);
                }),
                itemBuilder: (_, index) => ListTile(
                  key: ValueKey(order[index]),
                  leading: ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Tooltip(
                        message: '拖动排序',
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  ),
                  title: Text(widget.items[order[index]]!),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<FavoriteViewSettings?> showFavoriteFilters(
  BuildContext context,
  FavoriteViewSettings settings, {
  NetworkFavoriteFolder? remote,
  bool allowCustom = false,
}) => showDialog<FavoriteViewSettings>(
  context: context,
  builder: (_) => _FavoriteFiltersDialog(
    settings: settings,
    remote: remote,
    allowCustom: allowCustom,
  ),
);

class _FavoriteFiltersDialog extends StatefulWidget {
  const _FavoriteFiltersDialog({
    required this.settings,
    required this.remote,
    required this.allowCustom,
  });

  final FavoriteViewSettings settings;
  final NetworkFavoriteFolder? remote;
  final bool allowCustom;

  @override
  State<_FavoriteFiltersDialog> createState() => _FavoriteFiltersDialogState();
}

class _FavoriteFiltersDialogState extends State<_FavoriteFiltersDialog> {
  late var _draft =
      widget.remote != null &&
          !widget.allowCustom &&
          widget.settings.sort == FavoriteSort.custom
      ? widget.settings.copyWith(sort: FavoriteSort.newest)
      : widget.settings;

  String get _statesLabel =>
      _draft.states.length == FavoriteReadState.values.length
      ? '全部'
      : _draft.states.isEmpty
      ? '未选择'
      : FavoriteReadState.values
            .where(_draft.states.contains)
            .map((state) => state.label)
            .join('、');

  Widget _row(String label, Widget field) {
    if (MediaQuery.sizeOf(context).width < 348 ||
        MediaQuery.textScalerOf(context).scale(14) > 20) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Text(label), const SizedBox(height: 8), field],
      );
    }
    return Row(
      children: [
        Expanded(flex: 4, child: Text(label)),
        const SizedBox(width: 12),
        Expanded(flex: 5, child: field),
      ],
    );
  }

  Widget _readingStates() => MenuAnchor(
    menuChildren: [
      for (final state in FavoriteReadState.values)
        CheckboxMenuButton(
          value: _draft.states.contains(state),
          closeOnActivate: false,
          onChanged: (value) => setState(() {
            final states = {..._draft.states};
            if (value == true) {
              states.add(state);
            } else {
              states.remove(state);
            }
            _draft = _draft.copyWith(states: states);
          }),
          child: Text(state.label),
        ),
    ],
    builder: (context, controller, child) => OutlinedButton(
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
      style: OutlinedButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _statesLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final remote = widget.remote;
    const decoration = InputDecoration(
      border: OutlineInputBorder(),
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );
    return AlertDialog(
      title: const Text('筛选'),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _row('阅读状态', _readingStates()),
            if (remote == null ||
                remote.sorts.isNotEmpty ||
                widget.allowCustom) ...[
              const SizedBox(height: 20),
              _row(
                '排序方式',
                remote == null
                    ? DropdownButtonFormField<FavoriteSort>(
                        initialValue: _draft.sort,
                        isExpanded: true,
                        decoration: decoration,
                        items: [
                          for (final sort in FavoriteSort.values)
                            DropdownMenuItem(
                              value: sort,
                              child: Text(sort.label),
                            ),
                        ],
                        onChanged: (sort) => setState(
                          () => _draft = _draft.copyWith(sort: sort),
                        ),
                      )
                    : DropdownButtonFormField<String>(
                        initialValue:
                            _draft.sort == FavoriteSort.custom &&
                                widget.allowCustom
                            ? '__custom'
                            : remote.sorts.containsKey(_draft.remoteSort)
                            ? _draft.remoteSort
                            : '__website',
                        isExpanded: true,
                        decoration: decoration,
                        items: [
                          if (widget.allowCustom)
                            const DropdownMenuItem(
                              value: '__custom',
                              child: Text('自定义'),
                            ),
                          const DropdownMenuItem(
                            value: '__website',
                            child: Text('网站默认'),
                          ),
                          for (final entry in remote.sorts.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => _draft = FavoriteViewSettings(
                            states: _draft.states,
                            sort: value == '__custom'
                                ? FavoriteSort.custom
                                : FavoriteSort.newest,
                            remoteSort:
                                value == '__custom' || value == '__website'
                                ? null
                                : value,
                          ),
                        ),
                      ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _draft),
          child: const Text('应用'),
        ),
      ],
    );
  }
}

/// Fetching remains cancellable; after commit starts, leaving is blocked until
/// the single local transaction succeeds or fails.
class CopyNetworkFavoritesPage extends StatefulWidget {
  const CopyNetworkFavoritesPage({
    super.key,
    required this.service,
    required this.folder,
    required this.store,
  });
  final NetworkFavorites service;
  final NetworkFavoriteFolder folder;
  final Favorites store;
  @override
  State<CopyNetworkFavoritesPage> createState() =>
      _CopyNetworkFavoritesPageState();
}

class _CopyNetworkFavoritesPageState extends State<CopyNetworkFavoritesPage> {
  late final input = TextEditingController(text: widget.folder.name);
  late final lists = widget.store.load();
  int? target;
  bool busy = false;
  bool committing = false;
  bool cancelled = false;
  String? error;
  @override
  void dispose() {
    cancelled = true;
    input.dispose();
    super.dispose();
  }

  Future<void> copy() async {
    final name = input.text.trim();
    if (target == null && name.isEmpty) {
      setState(() => error = '名称不能为空');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final snapshot = await widget.store.load();
      if (target == null && snapshot.lists.any((l) => l.name == name)) {
        throw ArgumentError('文件夹名称已存在，请修改名称或选择已有文件夹');
      }
      final comics = await widget.service.comics(
        widget.folder.id,
        cancelled: () => cancelled,
      );
      if (!mounted || cancelled) return;
      setState(() => committing = true);
      await widget.store.copyToLocal(
        comics.map((c) => c.item).toList(),
        listId: target,
        name: target == null ? name : null,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = '复制失败：$e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          committing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !committing,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) cancelled = true;
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('转换为本地')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: FutureBuilder<FavoritesSnapshot>(
          future: lists,
          builder: (context, snapshot) => ListView(
            children: [
              const Text('复制整个网络收藏夹，不更改远端内容。复制后不再自动同步。'),
              const SizedBox(height: 20),
              if (snapshot.hasError)
                Text('无法加载本地文件夹：${snapshot.error}')
              else if (!snapshot.hasData)
                const LinearProgressIndicator()
              else
                DropdownButtonFormField<int>(
                  initialValue: target ?? -1,
                  decoration: const InputDecoration(labelText: '复制到'),
                  items: [
                    const DropdownMenuItem(value: -1, child: Text('新建文件夹')),
                    for (final list in snapshot.data!.lists)
                      DropdownMenuItem(value: list.id, child: Text(list.name)),
                  ],
                  onChanged: busy
                      ? null
                      : (value) =>
                            setState(() => target = value == -1 ? null : value),
                ),
              if (target == null)
                TextField(
                  controller: input,
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: '新文件夹名称'),
                ),
              const SizedBox(height: 20),
              if (error != null) Text(error!),
              if (busy) const LinearProgressIndicator(),
              FilledButton(
                onPressed: busy || !snapshot.hasData ? null : copy,
                child: Text(
                  busy
                      ? committing
                            ? '正在保存…'
                            : '正在获取全部收藏…'
                      : '复制',
                ),
              ),
              if (busy && !committing)
                TextButton(
                  onPressed: () {
                    cancelled = true;
                    Navigator.pop(context);
                  },
                  child: const Text('取消'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
