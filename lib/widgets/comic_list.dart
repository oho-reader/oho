import 'package:flutter/material.dart';

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, this.image});

  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    const unavailable = SizedBox(
      width: 96,
      height: 128,
      child: Icon(Icons.broken_image_outlined),
    );
    if (image == null) return unavailable;
    return Image(
      image: ResizeImage(image!, width: 288),
      width: 96,
      height: 128,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => unavailable,
    );
  }
}

class ComicListEntry {
  const ComicListEntry({
    required this.id,
    required this.title,
    required this.cover,
    required this.onOpen,
    this.coverLabel,
    this.footer,
  });

  final String id;
  final String title;
  final Widget cover;
  final VoidCallback onOpen;
  final String? coverLabel;
  final Widget? footer;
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

  @override
  State<ComicListPage> createState() => _ComicListPageState();
}

class _ComicListPageState extends State<ComicListPage> {
  final _selected = <String>{};
  bool _selecting = false;
  bool _deleting = false;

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
    final confirmed = await showDialog<bool>(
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
    IconButton(
      tooltip: '删除',
      visualDensity: VisualDensity.compact,
      onPressed: _selected.isEmpty ? null : _delete,
      icon: const Icon(Icons.delete_outline),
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
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: widget.entries.length,
      itemBuilder: (context, index) {
        final entry = widget.entries[index];
        final selected = _selected.contains(entry.id);
        return Ink(
          key: ValueKey(entry.id),
          color: selected
              ? Theme.of(context).colorScheme.secondaryContainer
              : null,
          child: InkWell(
            onTap: () => _selecting ? _toggle(entry.id) : entry.onOpen(),
            onLongPress: () {
              if (_selecting) {
                _toggle(entry.id);
              } else {
                setState(() {
                  _selecting = true;
                  _selected.add(entry.id);
                });
              }
            },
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
                        if (entry.coverLabel != null)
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
                              child: Text(
                                entry.coverLabel!,
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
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
                  if (_selecting) ...[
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
            absorbing: busy != null,
            child: Scaffold(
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
