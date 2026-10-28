import 'package:flutter/material.dart';

import '../../models/comics.dart';

class ComicListEntry {
  const ComicListEntry({
    required this.id,
    required this.title,
    required this.cover,
    required this.onOpen,
    this.coverLabel,
    this.footer,
    this.identity,
    this.isFavorite = false,
  });

  final String id;
  final String title;
  final Widget cover;
  final VoidCallback? onOpen;
  final String? coverLabel;
  final Widget? footer;
  final ComicIdentity? identity;
  final bool isFavorite;
}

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
    this.confirmDelete = true,
    this.drawer,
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
  final bool confirmDelete;
  final Widget? drawer;

  @override
  State<ComicListPage> createState() => _ComicListPageState();
}

class _ComicListPageState extends State<ComicListPage> {
  final _selected = <String>{};
  bool _selecting = false;
  bool _deleting = false;
  bool _adding = false;

  Future<void> _addToFavorites() async {
    final ids = Set<String>.of(_selected);
    if (ids.isEmpty) return;
    setState(() => _adding = true);
    try {
      final added = await widget.onAddToFavorites!(ids);
      if (added && mounted) {
        _exitSelection();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已添加到收藏')));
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
    _selected.retainAll(widget.entries.map((entry) => entry.id));
  }

  void _exitSelection() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  void _toggle(String id) => setState(() {
    if (!_selected.add(id)) _selected.remove(id);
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
              content: Text(widget.deleteMessage),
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
        () => _selected.addAll(widget.entries.map((entry) => entry.id)),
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
            .map((entry) => entry.id)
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
        } else {
          _addToFavorites();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'delete', child: Text('删除')),
        if (widget.onAddToFavorites != null)
          const PopupMenuItem(value: 'favorite', child: Text('添加到收藏')),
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
    return ComicList(
      entries: widget.entries,
      selectedIds: _selecting ? _selected : null,
      onSelect: _selecting ? _toggle : null,
      onLongPress: (id) {
        if (_selecting) {
          _toggle(id);
        } else {
          setState(() {
            _selecting = true;
            _selected.add(id);
          });
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = _deleting ? '正在删除…' : widget.busyMessage;
    return PopScope(
      canPop: busy == null && !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && busy == null && _selecting) _exitSelection();
      },
      child: Stack(
        children: [
          AbsorbPointer(
            absorbing: busy != null || _adding,
            child: Scaffold(
              drawer: _selecting ? null : widget.drawer,
              drawerEnableOpenDragGesture: false,
              appBar: AppBar(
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
              body: _body(),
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

/// Shared list presentation. Selection and page-level actions belong to callers.
class ComicList extends StatelessWidget {
  const ComicList({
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
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final selected = selectedIds?.contains(entry.id) ?? false;
        return Ink(
          key: ValueKey(entry.id),
          color: selected
              ? Theme.of(context).colorScheme.secondaryContainer
              : null,
          child: InkWell(
            onTap: onSelect == null ? entry.onOpen : () => onSelect!(entry.id),
            onLongPress: onLongPress == null
                ? null
                : () => onLongPress!(entry.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      children: [
                        entry.cover,
                        if (entry.isFavorite || entry.coverLabel != null)
                          Positioned(
                            top: 0,
                            left: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.blue.withValues(alpha: 0.9),
                                borderRadius: const BorderRadius.only(
                                  bottomRight: Radius.circular(6),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (entry.isFavorite)
                                    const Icon(
                                      Icons.favorite,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  if (entry.isFavorite &&
                                      entry.coverLabel != null)
                                    const SizedBox(width: 4),
                                  if (entry.coverLabel != null)
                                    Text(
                                      entry.coverLabel!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: SizedBox(
                      height: 128,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (entry.footer != null) ...[
                            const Spacer(),
                            entry.footer!,
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (selectedIds != null) ...[
                    const SizedBox(width: 16),
                    Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
