import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';
import 'comic_cover_badge.dart';
import 'comic_list_item.dart';

export 'comic_list_item.dart';

/// One list layout and selection interaction for local comics and history.
/// The caller owns loading and deletion semantics; this widget owns selection,
/// confirmation, busy feedback, and the shared action bar.
class ComicListPage extends StatefulWidget {
  const ComicListPage({
    super.key,
    required this.title,
    required this.entries,
    required this.emptyText,
    required this.onDelete,
    required this.deleteTitle,
    required this.deleteMessage,
    this.loading = false,
    this.error,
    this.onRetry,
    this.actions = const [],
    this.busyMessage,
    this.onAddToFavorites,
    this.onRefreshInformation,
    this.confirmDelete = true,
    this.drawer,
    this.header,
    this.grid = false,
    this.canDelete = true,
    this.onRefresh,
    this.onBack,
    this.bottomNavigationBar,
  });

  final String title;
  final List<ComicListEntry> entries;
  final String emptyText;
  final Future<void> Function(Set<String>) onDelete;
  final String Function(int count) deleteTitle;
  final String deleteMessage;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  final List<Widget> actions;
  final String? busyMessage;
  final Future<bool> Function(Set<String>)? onAddToFavorites;
  final Future<void> Function(ComicSummary)? onRefreshInformation;
  final bool confirmDelete;
  final Widget? drawer;
  final Widget? header;
  final bool grid;
  final bool canDelete;
  final Future<void> Function()? onRefresh;
  final VoidCallback? onBack;
  final Widget? bottomNavigationBar;

  @override
  State<ComicListPage> createState() => _ComicListPageState();
}

class _ComicListPageState extends State<ComicListPage> {
  final _selected = <String>{};
  final _expanded = <String>{};
  bool _selecting = false;
  bool _deleting = false;
  bool _adding = false;
  String? _refreshProgress;

  List<ComicSummary> get _refreshable => [
    for (final entry in widget.entries)
      if (entry.selectionIds.any(_selected.contains) &&
          entry.summary != null &&
          entry.summary!.sourceId != 'local')
        entry.summary!,
  ];

  Future<void> _refreshInformation() async {
    if (_refreshProgress != null) return;
    final comics = _refreshable;
    if (comics.isEmpty) return;
    final refresh = widget.onRefreshInformation!;
    final skipped = widget.entries
        .where(
          (entry) =>
              entry.selectionIds.any(_selected.contains) &&
              (entry.summary == null || entry.summary!.sourceId == 'local'),
        )
        .length;
    final failures = <String>[];
    var completed = 0;
    setState(() => _refreshProgress = '正在刷新信息：0 / ${comics.length}');
    for (final comic in comics) {
      try {
        await refresh(comic);
      } catch (error) {
        failures.add('${comic.title}：$error');
      }
      completed++;
      if (mounted) {
        setState(
          () => _refreshProgress = '正在刷新信息：$completed / ${comics.length}',
        );
      }
    }
    if (!mounted) return;
    setState(() => _refreshProgress = null);
    _exitSelection();
    final message =
        '刷新完成：成功 ${comics.length - failures.length}，失败 ${failures.length}'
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
                    title: const Text('刷新失败'),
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

  Future<void> _addToFavorites() async {
    final ids = Set<String>.of(_selected);
    if (ids.isEmpty) return;
    setState(() => _adding = true);
    try {
      final added = await widget.onAddToFavorites!(ids);
      if (added && mounted) {
        _exitSelection();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已更新收藏')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('添加失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _adding = false);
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

  Future<void> _delete() async {
    final ids = Set<String>.of(_selected);
    if (ids.isEmpty) return;
    final confirmed = !widget.confirmDelete
        ? true
        : await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(widget.deleteTitle(ids.length)),
              content: widget.deleteMessage.isEmpty
                  ? null
                  : Text(widget.deleteMessage),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('删除'),
                ),
              ],
            ),
          );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.onDelete(ids);
      if (mounted) _exitSelection();
    } catch (error) {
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
        } else if (action == 'refreshInformation') {
          _refreshInformation();
        } else {
          _addToFavorites();
        }
      },
      itemBuilder: (_) => [
        if (widget.canDelete)
          const PopupMenuItem(value: 'delete', child: Text('删除')),
        if (widget.onAddToFavorites != null)
          const PopupMenuItem(value: 'favorite', child: Text('添加到收藏')),
        if (widget.onRefreshInformation != null && _refreshable.isNotEmpty)
          const PopupMenuItem(value: 'refreshInformation', child: Text('刷新信息')),
      ],
    ),
  ];

  Widget _body() {
    if (widget.loading) return const Center(child: CircularProgressIndicator());
    if (widget.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.error!),
              TextButton(onPressed: widget.onRetry, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (widget.entries.isEmpty) return Center(child: Text(widget.emptyText));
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
    setState(() {
      _selecting = true;
      final entry = widget.entries.firstWhere((entry) => entry.id == id);
      if (entry.chapters.length > 1) {
        _expanded.add(id);
      } else {
        _selected.addAll(entry.selectionIds);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = _refreshProgress ?? (_deleting ? '正在删除…' : widget.busyMessage);
    final active = TickerMode.valuesOf(context).enabled;
    return PopScope(
      canPop: !active || (busy == null && !_selecting && widget.onBack == null),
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
            absorbing: busy != null || _adding,
            child: Scaffold(
              drawer: _selecting ? null : widget.drawer,
              drawerEnableOpenDragGesture: false,
              bottomNavigationBar: _selecting || widget.loading
                  ? null
                  : widget.bottomNavigationBar,
              appBar: AppBar(
                automaticallyImplyLeading: widget.header == null,
                leading: _selecting
                    ? IconButton(
                        tooltip: '取消选择',
                        onPressed: _exitSelection,
                        icon: const Icon(Icons.close),
                      )
                    : null,
                title: Text(
                  _selecting ? '已选 ${_selected.length}' : widget.title,
                ),
                actions: _selecting ? _selectionActions() : widget.actions,
              ),
              body: Column(
                children: [
                  if (!_selecting && widget.header != null) widget.header!,
                  Expanded(
                    child: widget.onRefresh == null
                        ? _body()
                        : RefreshIndicator(
                            onRefresh: widget.onRefresh!,
                            child: _body(),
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

class ComicGrid extends StatelessWidget {
  const ComicGrid({
    super.key,
    required this.entries,
    this.selectedIds,
    this.onSelect,
    this.onLongPress,
  });
  final List<ComicListEntry> entries;
  final Set<String>? selectedIds;
  final ValueChanged<String>? onSelect;
  final ValueChanged<String>? onLongPress;

  @override
  Widget build(BuildContext context) => GridView.builder(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 16, 24, 16),
    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 180,
      mainAxisExtent:
          166 +
          128 *
              (MediaQuery.textScalerOf(context).scale(11) / 11).clamp(
                1.0,
                double.infinity,
              ),
      crossAxisSpacing: 12,
      mainAxisSpacing: 16,
    ),
    itemCount: entries.length,
    itemBuilder: (context, index) {
      final entry = entries[index];
      final selected = selectedIds?.contains(entry.id) == true;
      return Material(
        key: ValueKey(entry.id),
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelect == null ? entry.onOpen : () => onSelect!(entry.id),
          onLongPress: () => onLongPress?.call(entry.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 160,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: FittedBox(fit: BoxFit.cover, child: entry.cover),
                    ),
                    if (entry.isFavorite || entry.coverLabel != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        child: ComicCoverBadge(
                          isFavorite: entry.isFavorite,
                          label: entry.coverLabel,
                        ),
                      ),
                    if (selectedIds != null)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Icon(
                          selected
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: IgnorePointer(
                  ignoring: selectedIds != null,
                  child: ComicListItemContent(entry: entry),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Shared list presentation. Selection and page-level actions belong to callers.
class ComicList extends StatelessWidget {
  const ComicList({
    super.key,
    required this.entries,
    this.selectedIds,
    this.onSelect,
    this.onLongPress,
    this.expandedIds = const {},
    this.onToggleExpanded,
    this.physics,
  });

  final ScrollPhysics? physics;
  final List<ComicListEntry> entries;
  final Set<String>? selectedIds;
  final ValueChanged<String>? onSelect;
  final ValueChanged<String>? onLongPress;
  final Set<String> expandedIds;
  final ValueChanged<String>? onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: physics,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final selected =
            selectedIds != null &&
            entry.selectionIds.every(selectedIds!.contains);
        return Column(
          children: [
            ComicListItem(
              key: ValueKey(entry.id),
              entry: entry,
              selected: selected,
              selecting: selectedIds != null,
              onTap: onSelect == null
                  ? entry.onOpen
                  : () => onSelect!(entry.id),
              onLongPress: onLongPress == null
                  ? null
                  : () => onLongPress!(entry.id),
              trailing: selectedIds != null && entry.chapters.length > 1
                  ? IconButton(
                      tooltip: expandedIds.contains(entry.id) ? '收起章节' : '展开章节',
                      onPressed: () => onToggleExpanded?.call(entry.id),
                      icon: Icon(
                        expandedIds.contains(entry.id)
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                    )
                  : null,
            ),
            if (selectedIds != null && expandedIds.contains(entry.id))
              for (final chapter in entry.chapters)
                CheckboxListTile(
                  key: ValueKey(chapter.id),
                  contentPadding: const EdgeInsets.only(left: 40, right: 16),
                  title: Text(chapter.title),
                  subtitle: chapter.group == null ? null : Text(chapter.group!),
                  value: selectedIds!.contains(chapter.id),
                  onChanged: (_) => onSelect?.call(chapter.id),
                ),
          ],
        );
      },
    );
  }
}
