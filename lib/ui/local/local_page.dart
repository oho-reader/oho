import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/comics.dart';
import '../favorites/favorites_controller.dart';
import '../history/history_controller.dart';
import '../shared/library_metadata.dart';
import '../shared/comic_list.dart';
import '../shared/comic_cover.dart';
import 'local_controller.dart';

class LocalComicsPage extends ConsumerStatefulWidget {
  const LocalComicsPage({super.key});

  @override
  ConsumerState<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends ConsumerState<LocalComicsPage> {
  bool _opening = false;
  bool _selectingFile = false;

  void _showError(String operation, Object error) {
    if (!mounted) return;
    final detail = error is FormatException ? error.message : '$error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$operation：$detail')));
  }

  Future<void> _import() async {
    if (_selectingFile || ref.read(localControllerProvider) != null) return;
    setState(() => _selectingFile = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip', 'cbz'],
      );
      if (file == null || !mounted) return;
      setState(() => _selectingFile = false);
      await ref
          .read(localControllerProvider.notifier)
          .importArchive(file.name, file.readAsByteStream());
    } catch (error) {
      _showError('导入失败', error);
    } finally {
      if (mounted) setState(() => _selectingFile = false);
    }
  }

  Future<void> _open(LocalComic comic) async {
    if (_opening) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    _opening = true;
    try {
      await ReadingNavigation(history: ref.read(historyProvider)).open(
        context,
        comic: ComicIdentity.local(comic.id),
        firstChapterId: 'main',
        loadChapter: (_) => catalog.chapter(comic),
      );
    } catch (error) {
      _showError('打开失败', error);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final comics = ref.watch(localComicsProvider);
    final catalog = ref.watch(localCatalogProvider);
    final busyMessage = ref.watch(localControllerProvider);
    return LibraryView(
      builder: (context, metadata) {
        final entries = [
          for (final comic in comics.asData?.value ?? <LocalComic>[])
            ComicListEntry(
              id: comic.id,
              identity: ComicIdentity.local(comic.id),
              title: comic.title,
              cover: ChapterCover(chapter: catalog?.chapter(comic)),
              onOpen: () => _open(comic),
            ),
        ];
        final error = comics.error ?? metadata.error;
        return ComicListPage(
          title: '本地漫画',
          entries: metadata.decorate(entries),
          onAddToFavorites: metadata.addAction(context, entries),
          loading: error == null && (comics.isLoading || metadata.loading),
          error: error == null ? null : '无法加载本地漫画或收藏进度：$error',
          onRetry: () {
            ref.read(localControllerProvider.notifier).retry();
            ref.invalidate(favoritesSnapshotProvider);
            ref.invalidate(historyEntriesProvider);
          },
          emptyText: '暂无本地漫画',
          busyMessage: _selectingFile ? '正在选择文件…' : busyMessage,
          onDelete: (ids) =>
              ref.read(localControllerProvider.notifier).delete(ids),
          deleteTitle: (count) => '删除 $count 本漫画？',
          deleteMessage: '将删除应用内的漫画文件、历史和阅读进度，此操作不可撤销。原始压缩包不受影响。',
          actions: [
            IconButton(
              tooltip: '导入漫画',
              onPressed: catalog == null || comics.isLoading ? null : _import,
              icon: const Icon(Icons.add),
            ),
          ],
        );
      },
    );
  }
}
