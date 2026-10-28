import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/comics.dart';
import '../../models/favorites.dart';
import '../../models/history.dart';
import '../../models/sources.dart';
import '../downloads/chapter_download_dialog.dart';
import '../favorites/favorites_controller.dart';
import '../history/history_controller.dart';
import '../read_later/read_later_controller.dart';
import '../shared/comic_cover.dart';
import '../shared/favorite_dialogs.dart';
import 'comic_detail_controller.dart';

Future<void> openComicDetail(BuildContext context, ComicSummary summary) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ComicDetailPage(summary: summary)),
    );

class ComicDetailPage extends ConsumerStatefulWidget {
  const ComicDetailPage({super.key, required this.summary});
  final ComicSummary summary;

  @override
  ConsumerState<ComicDetailPage> createState() => _ComicDetailPageState();
}

class _ComicDetailPageState extends ConsumerState<ComicDetailPage> {
  final _scroll = ScrollController();
  bool _descriptionExpanded = false;
  bool _opening = false;
  bool _editingFavorite = false;
  bool _editingReadLater = false;

  ComicDetailController get _controller =>
      ref.read(comicDetailControllerProvider(widget.summary));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadNearEnd);
  }

  void _loadNearEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final controller = _controller;
    if (controller.expanded &&
        !controller.loadingChapters &&
        controller.chapterError == null &&
        !controller.directory.complete &&
        _scroll.position.extentAfter < 400) {
      controller.loadChapters();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open([String? chapterId]) async {
    if (_opening) return;
    setState(() => _opening = true);
    final controller = _controller;
    try {
      final catalog = controller.catalog;
      final directory = controller.directory;
      final history = ref.read(historyProvider);
      final previous = await history?.find(controller.identity);
      final first = chapterId ?? previous?.chapterId ?? await directory.first();
      if (!mounted) return;
      await ReadingNavigation(
        history: history,
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: controller.identity,
        summary: controller.details.summary,
        firstChapterId: first,
        explicitChapterId: chapterId,
        loadChapter: (id) async {
          try {
            return await catalog.chapter(controller.identity, id);
          } on SourceException catch (error) {
            if (chapterId == null &&
                previous != null &&
                error.code == 'notFound') {
              throw const SourceException('notFound', '历史章节已失效，请重新选择章节');
            }
            rethrow;
          }
        },
        adjacentChapter: directory.adjacent,
        chapterDirectory: directory,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _favorite(bool isFavorite) async {
    final store = ref.read(favoritesProvider);
    if (store == null || _editingFavorite) return;
    setState(() => _editingFavorite = true);
    try {
      final controller = _controller;
      final item = FavoriteItem(
        controller.identity,
        controller.details.summary.title,
      );
      if (isFavorite) {
        await showEditFavoriteLists(context, store, item);
      } else {
        await showAddToFavorites(context, store, [item]);
      }
    } finally {
      if (mounted) setState(() => _editingFavorite = false);
    }
  }

  Future<void> _toggleReadLater(bool included) async {
    final store = ref.read(readLaterProvider);
    if (store == null || _editingReadLater) return;
    setState(() => _editingReadLater = true);
    try {
      if (included) {
        await store.delete([_controller.identity]);
      } else {
        await store.add(_controller.details.summary);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('更新稍后再看失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _editingReadLater = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(comicDetailControllerProvider(widget.summary));
    final favorites = ref.watch(favoritesSnapshotProvider);
    final history = ref.watch(historyEntriesProvider);
    final readLater = ref.watch(readLaterEntriesProvider);
    final queued =
        readLater.asData?.value.any(
          (comic) => comic.identity.key == controller.identity.key,
        ) ??
        false;
    final queueReady =
        ref.watch(readLaterProvider) != null &&
        !readLater.isLoading &&
        !readLater.hasError;
    final previous = history.asData?.value
        .where((entry) => entry.identity.key == controller.identity.key)
        .firstOrNull;
    final isFavorite =
        favorites.asData?.value.contains(controller.identity) ?? false;
    final store = ref.watch(favoritesProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final chapters = controller.visibleChapters;
        WidgetsBinding.instance.addPostFrameCallback((_) => _loadNearEnd());
        return Scaffold(
          appBar: AppBar(title: const Text('漫画详情')),
          body: RefreshIndicator(
            onRefresh: controller.refresh,
            child: ListView.builder(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: chapters.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _header(
                    controller,
                    previous,
                    isFavorite,
                    queued,
                    queueReady,
                    store != null &&
                        !favorites.isLoading &&
                        !favorites.hasError,
                  );
                }
                if (index == chapters.length + 1) {
                  return Column(
                    children: [
                      if (controller.loadingChapters)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(),
                        ),
                      if (controller.chapterError != null)
                        _Retry(
                          message: '章节加载失败：${controller.chapterError}',
                          onRetry: controller.loadChapters,
                        ),
                      if (!controller.loadingChapters &&
                          controller.chapterError == null &&
                          chapters.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('暂无章节'),
                        ),
                      if (controller.canExpand || controller.expanded)
                        TextButton(
                          onPressed: controller.toggleExpanded,
                          child: Text(controller.expanded ? '收起章节' : '展开全部章节'),
                        ),
                    ],
                  );
                }
                final chapter = chapters[index - 1];
                final selected = previous?.chapterId == chapter.id;
                return ListTile(
                  key: ValueKey(chapter.id),
                  title: Text(chapter.title),
                  subtitle: chapter.group == null ? null : Text(chapter.group!),
                  selected: selected,
                  trailing: selected ? const Icon(Icons.history) : null,
                  onTap: _opening ? null : () => _open(chapter.id),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _header(
    ComicDetailController controller,
    HistoryEntry? previous,
    bool isFavorite,
    bool queued,
    bool queueReady,
    bool favoritesReady,
  ) {
    final details = controller.details;
    final summary = details.summary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 112,
                height: 160,
                child: _DetailCover(
                  key: ValueKey('${summary.coverUrl}/${controller.catalog}'),
                  load: () => controller.catalog.cover(summary),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      summary.sourceId,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (details.status?.isNotEmpty == true) ...[
                      const SizedBox(height: 8),
                      Text(details.status!),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _opening || historyLoading ? null : () => _open(),
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  _opening
                      ? '打开中…'
                      : previous == null
                      ? '开始阅读'
                      : '继续阅读',
                ),
              ),
              if (ref.watch(downloadsProvider) != null &&
                  summary.sourceId != 'local')
                OutlinedButton.icon(
                  onPressed: () => showChapterDownloadDialog(
                    context,
                    comic: summary,
                    directory: controller.catalog.directory(
                      controller.identity,
                    ),
                    downloads: ref.read(downloadsProvider)!,
                  ),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('下载'),
                ),
              OutlinedButton.icon(
                onPressed: !favoritesReady || _editingFavorite
                    ? null
                    : () => _favorite(isFavorite),
                icon: Icon(isFavorite ? Icons.bookmark : Icons.bookmark_border),
                label: Text(isFavorite ? '已收藏' : '收藏'),
              ),
              OutlinedButton.icon(
                onPressed: !queueReady || _editingReadLater
                    ? null
                    : () => _toggleReadLater(queued),
                icon: Icon(
                  queued ? Icons.watch_later : Icons.watch_later_outlined,
                ),
                label: Text(queued ? '取消稍后再看' : '稍后再看'),
              ),
            ],
          ),
          if (previous != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '上次阅读：${previous.title} · 第 ${previous.pageIndex + 1} 页',
              ),
            ),
          if (controller.loadingDetails) const LinearProgressIndicator(),
          if (controller.detailError != null)
            _Retry(
              message: '信息加载失败：${controller.detailError}',
              onRetry: controller.loadDetails,
            ),
          const SizedBox(height: 16),
          if (summary.authors.isNotEmpty) ...[
            Text('作者', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final author in summary.authors) Chip(label: Text(author)),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (summary.tags.isNotEmpty) ...[
            Text('标签', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in summary.tags) Chip(label: Text(tag)),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (details.description?.isNotEmpty == true) ...[
            Text('简介', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Text(
              details.description!,
              maxLines: _descriptionExpanded ? null : 4,
              overflow: _descriptionExpanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
            TextButton(
              onPressed: () =>
                  setState(() => _descriptionExpanded = !_descriptionExpanded),
              child: Text(_descriptionExpanded ? '收起简介' : '展开简介'),
            ),
          ],
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  '章节',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton.icon(
                onPressed: controller.loadingChapters
                    ? null
                    : controller.toggleOrder,
                icon: Icon(
                  controller.descending
                      ? Icons.arrow_upward
                      : Icons.arrow_downward,
                ),
                label: Text(controller.descending ? '倒序' : '正序'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool get historyLoading => ref.read(historyEntriesProvider).isLoading;
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      children: [
        Text(message),
        TextButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
  );
}

class _DetailCover extends StatefulWidget {
  const _DetailCover({super.key, this.load});
  final Future<Uint8List> Function()? load;
  @override
  State<_DetailCover> createState() => _DetailCoverState();
}

class _DetailCoverState extends State<_DetailCover> {
  late final _bytes = widget.load?.call();
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover(
      image: snapshot.hasData ? MemoryImage(snapshot.data!) : null,
    ),
  );
}
