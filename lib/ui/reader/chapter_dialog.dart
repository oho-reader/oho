import 'package:material_ui/material_ui.dart';

import '../shared/loading_overlay.dart';

import '../../services/comics/comics.dart';
import '../shared/chapter_group_selector.dart';

Future<String?> showReaderChapters(
  BuildContext context,
  ComicDirectoryService directory,
  String current,
) => showDialog<String>(
  context: context,
  builder: (_) => _ChapterDialog(directory: directory, current: current),
);

class _ChapterDialog extends StatefulWidget {
  const _ChapterDialog({required this.directory, required this.current});
  final ComicDirectoryService directory;
  final String current;
  @override
  State<_ChapterDialog> createState() => _ChapterDialogState();
}

class _ChapterDialogState extends State<_ChapterDialog> {
  bool _loading = false;
  final _descendingGroups = <String?>{};
  String? _selectedGroup;
  bool _groupInitialized = false;
  Object? _error;

  String? get _group => _groupInitialized
      ? _selectedGroup
      : widget.directory.groups.keys.firstOrNull;
  bool get _descending => _descendingGroups.contains(_group);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool all = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (all) {
        await widget.directory.loadAll();
      } else {
        do {
          await widget.directory.loadNext();
        } while (mounted &&
            !widget.directory.complete &&
            !widget.directory.items.any((c) => c.id == widget.current));
        if (mounted && widget.directory.hasGroups) {
          await widget.directory.loadAll();
        }
      }
    } catch (error) {
      if (mounted) _error = error;
    } finally {
      if (mounted) {
        if (!_groupInitialized) {
          final current = widget.directory.items
              .where((c) => c.id == widget.current)
              .firstOrNull;
          if (current != null || widget.directory.complete) {
            _selectedGroup =
                current?.groupId ?? widget.directory.groups.keys.firstOrNull;
            // A current ungrouped chapter belongs to the default tab.
            if (current != null) _selectedGroup = current.groupId;
            _groupInitialized = true;
          }
        }
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.directory.groupItems(_group);
    final ordered = _descending ? items.reversed.toList() : items;
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('章节')),
          TextButton(
            onPressed: _loading
                ? null
                : () async {
                    if (!_descending && !widget.directory.complete) {
                      await _load(all: true);
                    }
                    if (mounted && _error == null) {
                      setState(() {
                        if (_descending) {
                          _descendingGroups.remove(_group);
                        } else {
                          _descendingGroups.add(_group);
                        }
                      });
                    }
                  },
            child: Text(_descending ? '倒序' : '正序'),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        height: 420,
        child: LoadingOverlay(
          loading: _loading,
          child: Column(
            children: [
              if (widget.directory.hasGroups)
                ChapterGroupSelector(
                  groups: widget.directory.groups,
                  selected: _group,
                  onSelected: _loading
                      ? null
                      : (id) => setState(() {
                          _selectedGroup = id;
                          _groupInitialized = true;
                        }),
                ),
              Expanded(
                child: ListView.builder(
                  itemCount: ordered.length,
                  itemBuilder: (context, index) {
                    final chapter = ordered[index];
                    return ListTile(
                      title: Text(chapter.title),
                      selected: chapter.id == widget.current,
                      trailing: chapter.id == widget.current
                          ? const Icon(Icons.bookmark)
                          : null,
                      onTap: () => Navigator.pop(context, chapter.id),
                    );
                  },
                ),
              ),
              if (_error != null) Text('加载失败：$_error'),
              if (!widget.directory.complete)
                TextButton(
                  onPressed: _loading ? null : _load,
                  child: Text(_error == null ? '加载更多' : '重试'),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
