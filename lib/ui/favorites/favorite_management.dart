import 'package:oho/ui/favorites/favorites_view_model.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/reorderable_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/favorites/favorite_folder_dialogs.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';

Future<bool?> confirmFavoriteDeletion(
  BuildContext context,
  String name, {
  bool remote = false,
}) => showConfirmationDialog(
  context,
  title: remote ? '删除“$name”？' : '是否删除文件夹“$name”？',
  confirmLabel: '删除',
  destructive: true,
);

Future<String?> editNetworkFolderName(
  BuildContext context,
  SourceFavoritesRepository service, {
  NetworkFavoriteFolder? folder,
}) => showDialog<String>(
  context: context,
  builder: (_) => FolderNameDialog<String>(
    initialName: folder?.name,
    validate: (name) => name.isEmpty ? '名称不能为空' : null,
    onSave: (name) => saveNetworkFavoriteFolder(service, folder, name),
  ),
);

class FavoriteOrderPage extends StatefulWidget {
  const FavoriteOrderPage({
    super.key,
    required this.title,
    required this.items,
    required this.onSave,
    this.itemBuilder,
  });
  final String title;
  final Map<String, String> items;
  final Future<void> Function(List<String>) onSave;
  final Widget Function(String id, Widget dragHandle)? itemBuilder;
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
    } catch (_) {
      if (mounted) setState(() => error = '排序保存失败');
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
      body: LoadingOverlay(
        loading: busy,
        error: error,
        onRetry: save,
        child: Column(
          children: [
            Expanded(
              child: AbsorbPointer(
                absorbing: busy,
                child: ReorderableListView.builder(
                  padding: EdgeInsets.zero,
                  buildDefaultDragHandles: false,
                  proxyDecorator: buildReorderProxy,
                  onReorderStart: reorderStarted,
                  itemCount: order.length,
                  onReorderItem: (oldIndex, newIndex) => setState(() {
                    final item = order.removeAt(oldIndex);
                    order.insert(newIndex, item);
                  }),
                  itemBuilder: (_, index) {
                    final id = order[index];
                    const handle = Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Tooltip(
                        message: '拖动排序',
                        triggerMode: TooltipTriggerMode.manual,
                        child: Icon(Icons.drag_handle),
                      ),
                    );
                    return ReorderablePressFeedback(
                      key: ValueKey(id),
                      child: ReorderablePressRegion(
                        index: index,
                        child:
                            widget.itemBuilder?.call(id, handle) ??
                            ListTile(
                              leading: handle,
                              title: Text(widget.items[id]!),
                            ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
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
  final SourceFavoritesRepository service;
  final NetworkFavoriteFolder folder;
  final FavoritesRepository store;
  @override
  State<CopyNetworkFavoritesDialog> createState() =>
      _CopyNetworkFavoritesDialogState();
}

class _CopyNetworkFavoritesDialogState
    extends State<CopyNetworkFavoritesDialog> {
  late final input = TextEditingController(text: widget.folder.name);
  late final _viewModel = FavoriteCopyViewModel(
    widget.store,
    widget.service,
    widget.folder,
  );
  bool createFolder = true;
  int? target;
  @override
  void initState() {
    super.initState();
    _viewModel.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _viewModel.removeListener(_changed);
    _viewModel.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> copy(int? listId) async {
    if (await _viewModel.copy(listId, input.text) && mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_viewModel.committing,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _viewModel.cancelled = true;
    },
    child: FutureBuilder<FavoritesSnapshot>(
      future: _viewModel.lists,
      builder: (context, snapshot) {
        final folders = snapshot.data?.lists ?? [];
        final selectedTarget = target ?? folders.firstOrNull?.id;
        final fieldError =
            _viewModel.error ?? (snapshot.hasError ? '无法加载本地文件夹' : null);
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
            child: LoadingOverlay(
              loading:
                  !snapshot.hasData && !snapshot.hasError || _viewModel.busy,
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
                          onChanged: _viewModel.busy
                              ? null
                              : (value) => setState(() {
                                  createFolder = value!;
                                  _viewModel.error = null;
                                }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (createFolder)
                    TextField(
                      controller: input,
                      enabled: !_viewModel.busy,
                      decoration: InputDecoration(
                        labelText: '文件夹名称',
                        errorText: fieldError,
                        errorMaxLines: 3,
                      ),
                      onChanged: (_) {
                        if (_viewModel.error != null) {
                          setState(() => _viewModel.error = null);
                        }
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
                      onChanged: _viewModel.busy || folders.isEmpty
                          ? null
                          : (value) => setState(() {
                              target = value;
                              _viewModel.error = null;
                            }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _viewModel.committing
                  ? null
                  : () {
                      _viewModel.cancelled = true;
                      Navigator.pop(context);
                    },
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed:
                  _viewModel.busy ||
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
