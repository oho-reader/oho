import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../content/reading_position.dart';
import '../../database/app_database.dart';
import '../../library/favorites/store.dart';
import '../../library/widgets/library_view.dart';
import '../../preferences/reader/preferences.dart';
import '../../reader/navigation/reading_navigation.dart';
import '../../widgets/comic_list.dart';
import '../storage/store.dart';

class LocalComicsPage extends StatefulWidget {
  const LocalComicsPage({
    super.key,
    required this.preferences,
    this.store,
    this.favorites,
  });

  final ReaderPreferences preferences;
  final LocalComicStore? store;
  final FavoritesStore? favorites;

  @override
  State<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends State<LocalComicsPage> {
  List<LocalComic> _comics = [];
  bool _loading = true;
  bool _opening = false;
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

  Future<void> _delete(Set<String> ids) async {
    try {
      await widget.store!.delete(ids);
    } catch (error) {
      throw StateError('删除或文件清理失败，残留文件将在下次启动时重试清理：$error');
    } finally {
      await _load();
    }
  }

  Future<void> _open(LocalComic comic) async {
    if (_opening) return;
    _opening = true;
    try {
      await ReadingNavigation(
        preferences: widget.preferences,
        history: widget.store?.history,
      ).open(
        context,
        comic: ComicIdentity.local(comic.id),
        firstChapterId: 'main',
        loadChapter: (_) => widget.store!.chapter(comic),
      );
    } catch (error) {
      _showError('打开失败', error);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => LibraryView(
    favorites: widget.favorites,
    history: widget.store?.history,
    builder: (context, metadata) {
      final entries = [
        for (final comic in _comics)
          ComicListEntry(
            id: comic.id,
            identity: ComicIdentity.local(comic.id),
            title: comic.title,
            cover: ComicCover(
              image: FileImage(widget.store!.chapter(comic).pageFile(0)),
            ),
            onOpen: () => _open(comic),
          ),
      ];
      return ComicListPage(
        title: '本地漫画',
        entries: metadata.decorate(entries),
        onAddToFavorites: metadata.addAction(context, entries),
        loading: _loading || metadata.loading && metadata.error == null,
        error:
            _loadError ??
            (metadata.error == null ? null : '无法加载收藏或进度：${metadata.error}'),
        onRetry: _load,
        emptyText: '暂无本地漫画',
        busyMessage: _busyMessage,
        onDelete: _delete,
        deleteTitle: (count) => '删除 $count 本漫画？',
        deleteMessage: '将删除应用内的漫画文件、历史和阅读进度，此操作不可撤销。原始压缩包不受影响。',
        actions: [
          IconButton(
            tooltip: '导入漫画',
            onPressed: widget.store == null || _loading ? null : _import,
            icon: const Icon(Icons.add),
          ),
        ],
      );
    },
  );
}
