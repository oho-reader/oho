import 'package:material_ui/material_ui.dart';

import '../shared/loading_overlay.dart';

import '../../services/comics/comics.dart';
import '../../services/downloads/downloads.dart';
import '../shared/chapter_group_selector.dart';

Future<void> openChapterDownloadPage(
  BuildContext context, {
  required ComicSummary comic,
  required ComicDirectoryService directory,
  required DownloadService downloads,
}) async {
  if (comic.readingMode == 'gallery') {
    await downloads.enqueue(comic, [
      ComicChapter(
        id: ComicsService.galleryUnitId,
        title: comic.title,
        order: 0,
      ),
    ]);
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ChapterDownloadPage(
        comic: comic,
        directory: directory,
        downloads: downloads,
      ),
    ),
  );
}

class ChapterDownloadPage extends StatefulWidget {
  const ChapterDownloadPage({
    super.key,
    required this.comic,
    required this.directory,
    required this.downloads,
  });

  final ComicSummary comic;
  final ComicDirectoryService directory;
  final DownloadService downloads;

  @override
  State<ChapterDownloadPage> createState() => _ChapterDownloadPageState();
}

class _ChapterDownloadPageState extends State<ChapterDownloadPage> {
  final _selected = <String>{};
  String? _selectedGroup;
  bool _hasSelectedGroup = false;
  String? get _group => _hasSelectedGroup
      ? _selectedGroup
      : widget.directory.groups.keys.firstOrNull;
  List<ComicChapter> get _visible => widget.directory.groupItems(_group);
  bool _loading = false;
  bool _saving = false;
  Object? _error;

  bool _available(ComicChapter chapter) =>
      !widget.downloads.contains(widget.comic.identity, chapter.id) &&
      !widget.downloads.pending(widget.comic.identity, chapter.id);

  Iterable<ComicChapter> get _selectedChapters => widget.directory.items.where(
    (chapter) => _selected.contains(chapter.id) && _available(chapter),
  );

  @override
  void initState() {
    super.initState();
    widget.downloads.model.addListener(_changed);
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.downloads.model.removeListener(_changed);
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
      if (mounted && widget.directory.hasGroups) {
        await widget.directory.loadAll();
      }
    } catch (error) {
      if (mounted) _error = error;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    try {
      await widget.downloads.enqueue(widget.comic, _selectedChapters);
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
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('选择下载章节'),
        actions: [
          IconButton(
            tooltip: widget.directory.hasGroups ? '全选当前分组' : '全选',
            icon: const Icon(Icons.select_all),
            onPressed: _saving || !widget.directory.complete
                ? null
                : () => setState(() {
                    _selected.addAll(
                      _visible.where(_available).map((c) => c.id),
                    );
                  }),
          ),
          IconButton(
            tooltip: widget.directory.hasGroups ? '取消选择当前分组' : '全不选',
            icon: const Icon(Icons.deselect),
            onPressed: _saving
                ? null
                : () => setState(() {
                    _selected.removeAll(_visible.map((c) => c.id));
                  }),
          ),
          IconButton(
            tooltip: widget.directory.hasGroups ? '反选当前分组' : '反选',
            icon: const Icon(Icons.flip_to_back),
            onPressed: _saving
                ? null
                : () => setState(() {
                    final inverted = _visible
                        .where(
                          (c) => _available(c) && !_selected.contains(c.id),
                        )
                        .map((c) => c.id)
                        .toSet();
                    _selected
                      ..removeAll(_visible.map((c) => c.id))
                      ..addAll(inverted);
                  }),
          ),
        ],
      ),
      body: LoadingOverlay(
        loading: _loading || _saving,
        error: _error == null ? null : '操作失败：$_error',
        onRetry: () => widget.directory.complete ? _confirm() : _load(),
        child: Column(
          children: [
            if (widget.directory.hasGroups)
              ChapterGroupSelector(
                groups: widget.directory.groups,
                selected: _group,
                onSelected: _saving || _loading
                    ? null
                    : (id) => setState(() {
                        _selectedGroup = id;
                        _hasSelectedGroup = true;
                      }),
              ),
            if (!widget.directory.complete)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('目录尚未加载完整'),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: _visible.length,
                itemBuilder: (context, index) {
                  final chapter = _visible[index];
                  final available = _available(chapter);
                  return CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.trailing,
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
            if (!widget.directory.complete)
              IconButton(
                tooltip: _error == null ? '加载更多章节' : '重试',
                onPressed: _loading || _saving ? null : _load,
                icon: Icon(_error == null ? Icons.expand_more : Icons.refresh),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _error != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving || _selectedChapters.isEmpty
                            ? null
                            : _confirm,
                        child: Text('下载（${_selectedChapters.length}）'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    ),
  );
}
