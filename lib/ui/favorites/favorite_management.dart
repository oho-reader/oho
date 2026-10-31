import 'package:flutter/material.dart';

import '../../models/favorites/favorites.dart';
import '../../models/favorites/view_settings.dart';
import '../../models/sources/api.dart' show SourceException;
import '../../services/favorites/network_favorites.dart';

Future<bool?> confirmFavoriteDeletion(
  BuildContext context,
  String name, {
  bool remote = false,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(remote ? '删除“$name”？' : '是否删除文件夹“$name”？'),
    content: remote ? const Text('将删除网站上的收藏文件夹，不会删除漫画内容。') : null,
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('取消'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
          foregroundColor: Theme.of(context).colorScheme.onError,
        ),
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
                padding: EdgeInsets.zero,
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
                      padding: EdgeInsets.symmetric(vertical: 12),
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
  FavoriteViewSettings settings,
) => showDialog<FavoriteViewSettings>(
  context: context,
  builder: (_) => _FavoriteFiltersDialog(settings: settings),
);

class _FavoriteFiltersDialog extends StatefulWidget {
  const _FavoriteFiltersDialog({required this.settings});

  final FavoriteViewSettings settings;

  @override
  State<_FavoriteFiltersDialog> createState() => _FavoriteFiltersDialogState();
}

class _FavoriteFiltersDialogState extends State<_FavoriteFiltersDialog> {
  late var _draft = widget.settings;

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
          child: Text(
            state.label,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
    ],
    builder: (context, controller, child) => OutlinedButton(
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
      style: OutlinedButton.styleFrom(
        textStyle: Theme.of(context).textTheme.bodyMedium,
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
    final textStyle = Theme.of(context).textTheme.bodyMedium;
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
            const SizedBox(height: 20),
            _row(
              '排序方式',
              DropdownButtonFormField<FavoriteSort>(
                style: textStyle,
                initialValue: _draft.sort,
                isExpanded: true,
                decoration: decoration,
                items: [
                  for (final sort in FavoriteSort.values)
                    DropdownMenuItem(value: sort, child: Text(sort.label)),
                ],
                onChanged: (sort) =>
                    setState(() => _draft = _draft.copyWith(sort: sort)),
              ),
            ),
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
class CopyNetworkFavoritesDialog extends StatefulWidget {
  const CopyNetworkFavoritesDialog({
    super.key,
    required this.service,
    required this.folder,
    required this.store,
  });
  final NetworkFavorites service;
  final NetworkFavoriteFolder folder;
  final Favorites store;
  @override
  State<CopyNetworkFavoritesDialog> createState() =>
      _CopyNetworkFavoritesDialogState();
}

class _CopyNetworkFavoritesDialogState
    extends State<CopyNetworkFavoritesDialog> {
  late final input = TextEditingController(text: widget.folder.name);
  late final lists = widget.store.load();
  bool createFolder = true;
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

  Future<void> copy(int? listId) async {
    if (busy) return;
    final name = input.text.trim();
    if (listId == null && name.isEmpty) {
      setState(() => error = '名称不能为空');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final snapshot = await widget.store.load();
      if (!mounted || cancelled) return;
      if (listId == null && snapshot.lists.any((l) => l.name == name)) {
        setState(() => error = '文件夹名称已存在');
        return;
      }
      final comics = await widget.service.allComics(
        widget.folder.id,
        cancelled: () => cancelled,
      );
      if (!mounted || cancelled) return;
      setState(() => committing = true);
      await widget.store.copyToLocal(
        comics.map((c) => c.item).toList(),
        listId: listId,
        name: listId == null ? name : null,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is SourceException
              ? e.message
              : e is ArgumentError
              ? '${e.message}'
              : '转换失败，请重试',
        );
      }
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
    child: FutureBuilder<FavoritesSnapshot>(
      future: lists,
      builder: (context, snapshot) {
        final folders = snapshot.data?.lists ?? [];
        final selectedTarget = target ?? folders.firstOrNull?.id;
        final fieldError = error ?? (snapshot.hasError ? '无法加载本地文件夹' : null);
        final textStyle = Theme.of(context).textTheme.bodyMedium;
        return AlertDialog(
          title: const Text('转换到本地'),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          scrollable: true,
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text('转换方式'),
                    const SizedBox(width: 16),
                    Expanded(
                      child: DropdownButtonFormField<bool>(
                        initialValue: createFolder,
                        style: textStyle,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: true,
                            child: Text(
                              '新建文件夹',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: false,
                            child: Text(
                              '添加到文件夹',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: busy
                            ? null
                            : (value) => setState(() {
                                createFolder = value!;
                                error = null;
                              }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (createFolder)
                  TextField(
                    controller: input,
                    enabled: !busy,
                    decoration: InputDecoration(
                      labelText: '文件夹名称',
                      errorText: fieldError,
                      errorMaxLines: 3,
                    ),
                    onChanged: (_) {
                      if (error != null) setState(() => error = null);
                    },
                  )
                else
                  DropdownButtonFormField<int>(
                    initialValue: selectedTarget,
                    style: textStyle,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: '目标文件夹',
                      errorText: fieldError,
                      errorMaxLines: 3,
                    ),
                    hint: folders.isEmpty && snapshot.hasData
                        ? const Text('暂无本地文件夹')
                        : null,
                    items: [
                      for (final list in folders)
                        DropdownMenuItem(
                          value: list.id,
                          child: Text(
                            list.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busy || folders.isEmpty
                        ? null
                        : (value) => setState(() {
                            target = value;
                            error = null;
                          }),
                  ),
                if (!snapshot.hasData && !snapshot.hasError || busy)
                  const LinearProgressIndicator(),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: committing
                  ? null
                  : () {
                      cancelled = true;
                      Navigator.pop(context);
                    },
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed:
                  busy ||
                      !snapshot.hasData ||
                      !createFolder && selectedTarget == null
                  ? null
                  : () => copy(createFolder ? null : selectedTarget),
              child: const Text('确认'),
            ),
          ],
        );
      },
    ),
  );
}
