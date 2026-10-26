import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../database/app_database.dart';
import '../../preferences/reader/preferences.dart';
import '../../reader/reader_page.dart';
import '../storage/store.dart';

class LocalComicsPage extends StatefulWidget {
  const LocalComicsPage({super.key, required this.preferences, this.store});

  final ReaderPreferences preferences;
  final LocalComicStore? store;

  @override
  State<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends State<LocalComicsPage> {
  List<LocalComic> _comics = [];
  final _selected = <String>{};
  bool _selecting = false;
  bool _loading = true;
  String? _loadError;
  String? _busyMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final comics = await widget.store?.list() ?? <LocalComic>[];
      if (!mounted) return;
      setState(() {
        _comics = comics;
        _selected.retainAll(comics.map((comic) => comic.id));
        _loadError = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = '无法加载本地漫画：$error';
        _loading = false;
      });
    }
  }

  void _showError(String operation, Object error) {
    if (!mounted) return;
    final detail = error is FormatException ? error.message : '$error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$operation：$detail')));
  }

  Future<void> _import() async {
    final store = widget.store;
    if (store == null || _busyMessage != null) return;
    setState(() => _busyMessage = '正在选择文件…');
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip', 'cbz'],
      );
      if (file == null || !mounted) return;
      setState(() => _busyMessage = '正在导入…');
      await store.importArchive(file.name, file.readAsByteStream());
      await _load();
    } catch (error) {
      _showError('导入失败', error);
    } finally {
      if (mounted) setState(() => _busyMessage = null);
    }
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggle(LocalComic comic) {
    setState(() {
      if (!_selected.add(comic.id)) _selected.remove(comic.id);
    });
  }

  Future<void> _delete() async {
    final store = widget.store;
    if (store == null || _selected.isEmpty) return;
    final ids = Set<String>.of(_selected);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 ${ids.length} 本漫画？'),
        content: const Text('将删除应用内的漫画文件和记录，此操作不可撤销。原始压缩包不受影响。'),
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
    setState(() => _busyMessage = '正在删除…');
    try {
      await store.delete(ids);
      if (mounted) _exitSelection();
    } catch (error) {
      _showError('删除或文件清理失败，残留文件将在下次启动时重试清理', error);
    } finally {
      await _load();
      if (mounted) setState(() => _busyMessage = null);
    }
  }

  void _open(LocalComic comic) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          chapter: widget.store!.chapter(comic),
          preferences: widget.preferences,
        ),
      ),
    );
  }

  List<Widget> _selectionActions() => [
    IconButton(
      tooltip: '全选',
      visualDensity: VisualDensity.compact,
      onPressed: () => setState(() {
        _selected.addAll(_comics.map((comic) => comic.id));
      }),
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
        final inverted = _comics
            .map((comic) => comic.id)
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!),
              TextButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_comics.isEmpty) {
      return const Center(child: Text('暂无本地漫画'));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _comics.length,
      itemBuilder: (context, index) {
        final comic = _comics[index];
        final selected = _selected.contains(comic.id);
        return Ink(
          key: ValueKey(comic.id),
          color: selected
              ? Theme.of(context).colorScheme.secondaryContainer
              : null,
          child: InkWell(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.file(
                      widget.store!.chapter(comic).pageFile(0),
                      width: 96,
                      height: 128,
                      cacheWidth: 288,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 96,
                        height: 128,
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      comic.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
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
            onTap: () => _selecting ? _toggle(comic) : _open(comic),
            onLongPress: () {
              if (_selecting) {
                _toggle(comic);
              } else {
                setState(() {
                  _selecting = true;
                  _selected.add(comic.id);
                });
              }
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _busyMessage == null && !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _busyMessage == null && _selecting) _exitSelection();
      },
      child: Stack(
        children: [
          AbsorbPointer(
            absorbing: _busyMessage != null,
            child: Scaffold(
              appBar: AppBar(
                leading: _selecting
                    ? IconButton(
                        tooltip: '取消选择',
                        onPressed: _exitSelection,
                        icon: const Icon(Icons.close),
                      )
                    : null,
                title: Text(_selecting ? '已选 ${_selected.length}' : '本地漫画'),
                actions: _selecting
                    ? _selectionActions()
                    : [
                        IconButton(
                          tooltip: '导入漫画',
                          onPressed: widget.store == null || _loading
                              ? null
                              : _import,
                          icon: const Icon(Icons.add),
                        ),
                      ],
              ),
              body: _body(),
            ),
          ),
          if (_busyMessage != null) ...[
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
                      Text(_busyMessage!),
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
