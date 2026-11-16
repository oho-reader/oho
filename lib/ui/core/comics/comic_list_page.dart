import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/ui/core/comics/comic_list.dart';

/// Shared comic lists with explicit selection and long-press action menus.
/// The caller owns loading and deletion semantics; this widget owns selection,
/// confirmation, busy feedback, and the shared action bar.
class ComicListPage extends StatefulWidget {
  const ComicListPage({
    super.key,
    required this.title,
    required this.entries,
    required this.onDelete,
    required this.deleteTitle,
    required this.deleteMessage,
    this.loading = false,
    this.error,
    this.onRetry,
    this.actions = const [],
    this.busyMessage,
    this.onAddToFavorites,
    this.onExport,
    this.onRefreshInformation,
    this.onFailure,
    this.confirmDelete = true,
    this.drawer,
    this.header,
    this.selectionHeaderBuilder,
    this.grid = false,
    this.canDelete = true,
    this.onRefresh,
    this.onBack,
    this.bottomNavigationBar,
    this.showSelectionAction = true,
    this.onEntryLongPress,
    this.entryMenuActions,
    this.entryDeleteLabel = '删除',
    this.entryBuilder,
    this.sectionTitle,
    this.refreshInformationLabel = '刷新信息',
    this.deleteLabel = '删除',
  });

  final String title;
  final String? Function(ComicListEntry entry)? sectionTitle;
  final String refreshInformationLabel;
  final String deleteLabel;
  final List<ComicListEntry> entries;
  final Future<void> Function(Set<String>) onDelete;
  final String Function(int count) deleteTitle;
  final String deleteMessage;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  final List<Widget> actions;
  final String? busyMessage;
  final Future<bool> Function(Set<String>)? onAddToFavorites;
  final Future<void> Function(Set<String>)? onExport;
  final Future<void> Function(ComicSummary)? onRefreshInformation;
  final void Function(String action, Object error, StackTrace stack)? onFailure;
  final bool confirmDelete;
  final Widget? drawer;
  final Widget? header;

  /// Replaces the header with selection controls while preserving the app bar.
  final Widget Function(Widget selectionToolbar)? selectionHeaderBuilder;
  final bool grid;
  final bool canDelete;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onBack;
  final Widget? bottomNavigationBar;
  final bool showSelectionAction;
  final void Function(String id, Offset position)? onEntryLongPress;
  final List<PopupMenuEntry<VoidCallback>> Function(ComicListEntry entry)?
  entryMenuActions;
  final String entryDeleteLabel;
  final Widget Function(
    ComicListEntry entry,
    bool selected,
    VoidCallback onTap,
    VoidCallback onLongPress,
  )?
  entryBuilder;

  @override
  State<ComicListPage> createState() => _ComicListPageState();
}

class _ComicListPageState extends State<ComicListPage> {
  final _selected = <String>{};
  final _expanded = <String>{};
  Offset _pressPosition = Offset.zero;
  bool _selecting = false;
  bool _deleting = false;
  bool _adding = false;
  bool _exporting = false;
  String? _refreshProgress;

  List<ComicSummary> _refreshableFor(Set<String> ids) => [
    for (final entry in widget.entries)
      if (entry.selectionIds.any(ids.contains) &&
          entry.summary != null &&
          entry.summary!.sourceId != 'local')
        entry.summary!,
  ];

  List<ComicSummary> get _refreshable => _refreshableFor(_selected);

  Future<void> _refreshInformation([Set<String>? ids]) async {
    if (_refreshProgress != null) return;
    final selection = ids ?? Set.of(_selected);
    final comics = _refreshableFor(selection);
    if (comics.isEmpty) return;
    final refresh = widget.onRefreshInformation!;
    final skipped = widget.entries
        .where(
          (entry) =>
              entry.selectionIds.any(selection.contains) &&
              (entry.summary == null || entry.summary!.sourceId == 'local'),
        )
        .length;
    final failures = <String>[];
    var completed = 0;
    setState(
      () => _refreshProgress =
          '正在${widget.refreshInformationLabel}：0 / ${comics.length}',
    );
    for (final comic in comics) {
      try {
        await refresh(comic);
      } catch (error, stack) {
        widget.onFailure?.call(
          'Refresh comic information failed',
          error,
          stack,
        );
        failures.add('${comic.title}：$error');
      }
      completed++;
      if (mounted) {
        setState(
          () => _refreshProgress =
              '正在${widget.refreshInformationLabel}：$completed / ${comics.length}',
        );
      }
    }
    if (!mounted) return;
    setState(() => _refreshProgress = null);
    _exitSelection();
    final message =
        '${widget.refreshInformationLabel}完成：成功 ${comics.length - failures.length}，失败 ${failures.length}'
        '${skipped == 0 ? '' : '，跳过 $skipped 部本地漫画'}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: failures.isEmpty
            ? null
            : SnackBarAction(
                label: '查看原因',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text('${widget.refreshInformationLabel}失败'),
                    content: SingleChildScrollView(
                      child: Text(failures.join('\n\n')),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Future<void> _addToFavorites([Set<String>? selection]) async {
    final ids = Set<String>.of(selection ?? _selected);
    if (ids.isEmpty) return;
    setState(() => _adding = true);
    try {
      final added = await widget.onAddToFavorites!(ids);
      if (added && mounted) {
        _exitSelection();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已更新收藏')));
      }
    } catch (error, stack) {
      widget.onFailure?.call('Add comics to favorites failed', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('添加失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _export([Set<String>? selection]) async {
    setState(() => _exporting = true);
    try {
      await widget.onExport!(Set.of(selection ?? _selected));
    } catch (error, stack) {
      widget.onFailure?.call('Export selected comics failed', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  void didUpdateWidget(ComicListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selected.retainAll(widget.entries.expand((entry) => entry.selectionIds));
  }

  void _exitSelection() => setState(() {
    _selecting = false;
    _selected.clear();
    _expanded.clear();
  });

  void _toggle(String id) => setState(() {
    final entry = widget.entries.where((entry) => entry.id == id).firstOrNull;
    if (entry != null && entry.chapters.length > 1 && !_expanded.contains(id)) {
      _expanded.add(id);
      return;
    }
    final ids = entry?.selectionIds.toSet() ?? {id};
    if (ids.every(_selected.contains)) {
      _selected.removeAll(ids);
    } else {
      _selected.addAll(ids);
    }
  });

  Future<void> _delete([Set<String>? selection]) async {
    final ids = Set<String>.of(selection ?? _selected);
    if (ids.isEmpty) return;
    final confirmed = !widget.confirmDelete
        ? true
        : await showConfirmationDialog(
            context,
            title: widget.deleteTitle(ids.length),
            message: widget.deleteMessage,
            confirmLabel: widget.deleteLabel,
            destructive: true,
          );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.onDelete(ids);
      if (mounted) _exitSelection();
    } catch (error, stack) {
      widget.onFailure?.call('Delete selected comics failed', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  List<Widget> _selectionActions() => [
    IconButton(
      tooltip: '全选',
      visualDensity: VisualDensity.compact,
      onPressed: () => setState(
        () => _selected.addAll(
          widget.entries.expand((entry) => entry.selectionIds),
        ),
      ),
      icon: const Icon(Icons.select_all),
    ),
    IconButton(
      tooltip: '全不选',
      visualDensity: VisualDensity.compact,
      onPressed: () => setState(_selected.clear),
      icon: const Icon(Icons.deselect),
    ),
    IconButton(
      tooltip: '反选',
      visualDensity: VisualDensity.compact,
      onPressed: () => setState(() {
        final inverted = widget.entries
            .expand((entry) => entry.selectionIds)
            .where((id) => !_selected.contains(id))
            .toSet();
        _selected
          ..clear()
          ..addAll(inverted);
      }),
      icon: const Icon(Icons.flip_to_back),
    ),
    PopupMenuButton<String>(
      tooltip: '操作',
      enabled: _selected.isNotEmpty,
      icon: const Icon(Icons.more_vert),
      onSelected: (action) {
        if (action == 'delete') {
          _delete();
        } else if (action == 'export') {
          _export();
        } else if (action == 'refreshInformation') {
          _refreshInformation();
        } else {
          _addToFavorites();
        }
      },
      itemBuilder: (_) => [
        if (widget.onExport != null)
          const PopupMenuItem(value: 'export', child: Text('导出')),
        if (widget.onAddToFavorites != null)
          const PopupMenuItem(value: 'favorite', child: Text('添加到收藏')),
        if (widget.onRefreshInformation != null && _refreshable.isNotEmpty)
          PopupMenuItem(
            value: 'refreshInformation',
            child: Text(widget.refreshInformationLabel),
          ),
        if (widget.canDelete)
          PopupMenuItem(
            value: 'delete',
            child: DestructiveMenuLabel(widget.deleteLabel),
          ),
      ],
    ),
  ];

  Widget _body() {
    if (widget.loading) return const Center(child: CircularProgressIndicator());
    if (widget.error != null) {
      return PageError(message: widget.error!, onRetry: widget.onRetry);
    }
    if (widget.entries.isEmpty) return const SizedBox.expand();
    if (widget.entryBuilder != null) {
      return ListView.builder(
        itemCount: widget.entries.length,
        itemBuilder: (context, index) {
          final entry = widget.entries[index];
          return widget.entryBuilder!(entry, _selected.contains(entry.id), () {
            if (_selecting) {
              _toggle(entry.id);
            } else {
              entry.onOpen?.call();
            }
          }, () => _longPress(entry.id));
        },
      );
    }
    if (widget.grid) {
      return ComicGrid(
        entries: widget.entries,
        selectedIds: _selecting ? _selected : null,
        onSelect: _selecting ? _toggle : null,
        onLongPress: _longPress,
      );
    }
    return ComicList(
      entries: widget.entries,
      sectionTitle: widget.sectionTitle,
      selectedIds: _selecting ? _selected : null,
      onSelect: _selecting ? _toggle : null,
      expandedIds: _expanded,
      onToggleExpanded: (id) => setState(() {
        if (!_expanded.add(id)) _expanded.remove(id);
      }),
      onLongPress: _longPress,
    );
  }

  void _longPress(String id) {
    if (_selecting) {
      _toggle(id);
      return;
    }
    if (widget.onEntryLongPress != null) {
      widget.onEntryLongPress!(id, _pressPosition);
      return;
    }
    _showEntryMenu(id);
  }

  Future<void> _showEntryMenu(String id) async {
    final entry = widget.entries.firstWhere((entry) => entry.id == id);
    final ids = entry.selectionIds.toSet();
    final size = MediaQuery.sizeOf(context);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        _pressPosition & Size.zero,
        Offset.zero & size,
      ),
      items: [
        ...?widget.entryMenuActions?.call(entry),
        if (widget.entryMenuActions == null && entry.onOpen != null)
          PopupMenuItem(value: entry.onOpen, child: const Text('阅读')),
        if (widget.onExport != null)
          PopupMenuItem(value: () => _export(ids), child: const Text('导出')),
        if (widget.onAddToFavorites != null)
          PopupMenuItem(
            value: () => _addToFavorites(ids),
            child: const Text('添加收藏'),
          ),
        if (widget.onRefreshInformation != null &&
            _refreshableFor(ids).isNotEmpty)
          PopupMenuItem(
            value: () => _refreshInformation(ids),
            child: Text(widget.refreshInformationLabel),
          ),
        if (widget.canDelete)
          PopupMenuItem(
            value: () => _delete(ids),
            child: DestructiveMenuLabel(widget.entryDeleteLabel),
          ),
      ],
    );
    if (mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final busy =
        _refreshProgress ??
        (_deleting ? '正在${widget.deleteLabel}…' : widget.busyMessage);
    final active = TickerMode.valuesOf(context).enabled;
    final selectionInAppBar =
        _selecting && widget.selectionHeaderBuilder == null;
    final selectionClose = IconButton(
      tooltip: '取消选择',
      onPressed: _exitSelection,
      icon: const Icon(Icons.close),
    );
    return PopScope(
      canPop:
          !active ||
          (busy == null && !_exporting && !_selecting && widget.onBack == null),
      onPopInvokedWithResult: (didPop, _) {
        if (!active || didPop || busy != null) return;
        if (_selecting) {
          _exitSelection();
        } else {
          widget.onBack?.call();
        }
      },
      child: Stack(
        children: [
          AbsorbPointer(
            absorbing: busy != null || _adding || _exporting,
            child: Scaffold(
              drawer: _selecting ? null : widget.drawer,
              drawerEnableOpenDragGesture: false,
              bottomNavigationBar: _selecting || widget.loading
                  ? null
                  : widget.bottomNavigationBar,
              appBar: AppBar(
                automaticallyImplyLeading: widget.header == null,
                leading: selectionInAppBar ? selectionClose : null,
                title: Text(
                  selectionInAppBar ? '已选 ${_selected.length}' : widget.title,
                ),
                actions: selectionInAppBar
                    ? _selectionActions()
                    : [
                        ...widget.actions,
                        if (widget.showSelectionAction)
                          IconButton(
                            tooltip: '多选',
                            onPressed: () => setState(() => _selecting = true),
                            icon: const Icon(Icons.checklist),
                          ),
                      ],
              ),
              body: Column(
                children: [
                  if (_selecting && widget.selectionHeaderBuilder != null)
                    widget.selectionHeaderBuilder!(
                      Row(
                        children: [
                          selectionClose,
                          Expanded(
                            child: Text(
                              '已选 ${_selected.length}',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          ..._selectionActions(),
                        ],
                      ),
                    )
                  else if (!_selecting && widget.header != null)
                    widget.header!,
                  Expanded(
                    child: Listener(
                      onPointerDown: (event) => _pressPosition = event.position,
                      child: widget.onRefresh == null
                          ? _body()
                          : RefreshIndicator(
                              onRefresh: widget.onRefresh!,
                              child: _body(),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (busy != null) ...[
            const Positioned.fill(
              child: ModalBarrier(dismissible: false, color: Colors.black38),
            ),
            Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(busy),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
