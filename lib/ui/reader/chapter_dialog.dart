import 'package:material_ui/material_ui.dart';

import '../../services/comics/comics.dart';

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
  bool _descending = false;
  Object? _error;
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
        await widget.directory.loadNext();
      }
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.directory.items;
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
                      setState(() => _descending = !_descending);
                    }
                  },
            child: Text(_descending ? '倒序' : '正序'),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        height: 420,
        child: Column(
          children: [
            if (_loading) const LinearProgressIndicator(),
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
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
