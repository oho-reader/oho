import 'package:flutter/material.dart';

import '../../models/comics.dart';
import '../../models/downloads.dart';

Future<void> showChapterDownloadDialog(
  BuildContext context, {
  required ComicSummary comic,
  required ComicDirectory directory,
  required Downloads downloads,
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      _DownloadDialog(comic: comic, directory: directory, downloads: downloads),
);

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({
    required this.comic,
    required this.directory,
    required this.downloads,
  });
  final ComicSummary comic;
  final ComicDirectory directory;
  final Downloads downloads;
  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  final _selected = <String>{};
  bool _loading = false;
  bool _saving = false;
  Object? _error;
  bool _available(ComicChapter chapter) =>
      !widget.downloads.contains(widget.comic.identity, chapter.id) &&
      !widget.downloads.pending(widget.comic.identity, chapter.id);
  @override
  void initState() {
    super.initState();
    widget.downloads.addListener(_changed);
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.downloads.removeListener(_changed);
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.directory.loadNext();
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    try {
      await widget.downloads.enqueue(
        widget.comic,
        widget.directory.items.where(
          (c) => _selected.contains(c.id) && _available(c),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('选择下载章节'),
    content: SizedBox(
      width: 440,
      height: 460,
      child: Column(
        children: [
          Wrap(
            children: [
              TextButton(
                onPressed: _saving || !widget.directory.complete
                    ? null
                    : () => setState(() {
                        _selected.addAll(
                          widget.directory.items
                              .where(_available)
                              .map((c) => c.id),
                        );
                      }),
                child: const Text('全选未下载'),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        final inverted = widget.directory.items
                            .where(
                              (c) => _available(c) && !_selected.contains(c.id),
                            )
                            .map((c) => c.id)
                            .toSet();
                        _selected
                          ..clear()
                          ..addAll(inverted);
                      }),
                child: const Text('反选'),
              ),
            ],
          ),
          if (!widget.directory.complete) const Text('目录尚未加载完整，全选暂不可用'),
          if (_loading || _saving) const LinearProgressIndicator(),
          Expanded(
            child: ListView.builder(
              itemCount: widget.directory.items.length,
              itemBuilder: (context, index) {
                final chapter = widget.directory.items[index];
                final available = _available(chapter);
                return CheckboxListTile(
                  title: Text(chapter.title),
                  subtitle: available
                      ? null
                      : Text(
                          widget.downloads.contains(
                                widget.comic.identity,
                                chapter.id,
                              )
                              ? '已下载'
                              : '已在下载队列',
                        ),
                  value: available && _selected.contains(chapter.id),
                  onChanged: !available || _saving
                      ? null
                      : (value) => setState(() {
                          if (value == true) {
                            _selected.add(chapter.id);
                          } else {
                            _selected.remove(chapter.id);
                          }
                        }),
                );
              },
            ),
          ),
          if (_error != null) Text('操作失败：$_error'),
          if (!widget.directory.complete)
            TextButton(
              onPressed: _loading || _saving ? null : _load,
              child: Text(_error == null ? '加载更多章节' : '重试'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _saving || _selected.isEmpty ? null : _confirm,
        child: const Text('确认下载'),
      ),
    ],
  );
}
