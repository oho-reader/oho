import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../models/favorites/favorites.dart';
import '../../models/history/history.dart';
import '../../services/favorites/network_favorites.dart';
import '../favorites/network_favorite_selection_page.dart';
import '../downloads/chapter_download_page.dart';
import '../favorites/favorites_controller.dart';
import '../history/history_controller.dart';
import '../read_later/read_later_controller.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_tags.dart';
import '../favorites/favorite_selection_page.dart';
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
  bool _scrolled = false;

  ComicDetailController get _controller =>
      ref.read(comicDetailControllerProvider(widget.summary));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadNearEnd);
  }

  void _loadNearEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final scrolled = _scroll.offset > 180;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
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
      await ReadingNavigation(
        history: history,
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: controller.identity,
        summary: controller.details.summary,
        explicitChapterId: chapterId,
        loadChapter: (id) => catalog.chapter(controller.identity, id),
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
        summary: controller.details.summary,
      );
      final sources = ref.read(sourceCatalogProvider);
      if (sources?.model.favoriteSources.any(
            (s) => s.id == item.identity.source,
          ) ==
          true) {
        final network = await chooseNetworkFavoriteDestination(context);
        if (network == null || !mounted) return;
        if (network) {
          final plugin = await sources!.load(item.identity.source);
          if (!mounted) return;
          await Navigator.of(context).push(
            MaterialPageRoute<bool>(
              builder: (_) => NetworkFavoriteSelectionPage(
                service: NetworkFavorites(plugin),
                items: [item],
                editing: true,
              ),
            ),
          );
          if (mounted) {
            ref.invalidate(networkFavoriteFoldersProvider);
            ref.invalidate(networkFavoriteComicsProvider);
          }
          return;
        }
      }
      if (!mounted) return;
      if (isFavorite) {
        await openEditFavoriteLists(context, store, item);
      } else {
        await openAddToFavorites(context, store, [item]);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('收藏操作失败：$error')));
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
          appBar: AppBar(
            title: _scrolled ? Text(controller.details.summary.title) : null,
          ),
          floatingActionButton: _scrolled
              ? FloatingActionButton.small(
                  tooltip: '回到顶部',
                  onPressed: () => _scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  ),
                  child: const Icon(Icons.arrow_upward),
                )
              : null,
          body: RefreshIndicator(
            onRefresh: controller.refresh,
            child: ListView.builder(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: (chapters.length + 1) ~/ 2 + 2,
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
                if (index == (chapters.length + 1) ~/ 2 + 1) {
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
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                controller.expanded
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                controller.expanded
                                    ? '收起章节'
                                    : '显示全部 (${controller.groupChapterCount}${controller.directory.complete ? '' : '+'})',
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                }
                final first = (index - 1) * 2;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _chapterButton(chapters[first], previous),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: first + 1 < chapters.length
                            ? _chapterButton(chapters[first + 1], previous)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final groups = summary.tagGroups;
    final canDownload =
        ref.watch(downloadsProvider) != null && summary.sourceId != 'local';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 104,
                height: 148,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _DetailCover(
                    key: ValueKey('${summary.coverUrl}/${controller.catalog}'),
                    load: () => controller.catalog.cover(summary),
                  ),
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
              OutlinedButton.icon(
                style: _secondaryActionStyle,
                onPressed: !favoritesReady || _editingFavorite
                    ? null
                    : () => _favorite(isFavorite),
                icon: Icon(
                  isFavorite ? Icons.bookmark : Icons.bookmark_border,
                  color: favoritesReady ? colors.primary : null,
                ),
                label: Text(isFavorite ? '已收藏' : '收藏'),
              ),
              OutlinedButton.icon(
                style: _secondaryActionStyle,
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
          const SizedBox(height: 16),
          Row(
            children: [
              if (canDownload) ...[
                Expanded(
                  child: FilledButton.icon(
                    style: _primaryActionStyle,
                    onPressed: () => openChapterDownloadPage(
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
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: FilledButton.icon(
                  style: _primaryActionStyle,
                  onPressed: _opening || historyLoading ? null : () => _open(),
                  icon: const Icon(Icons.play_circle_outline),
                  label: Text(
                    _opening
                        ? '打开中…'
                        : previous == null
                        ? '开始阅读'
                        : '继续阅读',
                  ),
                ),
              ),
            ],
          ),
          if (previous != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history, color: colors.primary, size: 20),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '上次阅读：${previous.title} · 第 ${previous.pageIndex + 1} 页',
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (controller.loadingDetails) const LinearProgressIndicator(),
          if (controller.detailError != null)
            _Retry(
              message: '信息加载失败：${controller.detailError}',
              onRetry: controller.loadDetails,
            ),

          if (details.description?.isNotEmpty == true) ...[
            _sectionHeading('简介'),
            Text(
              details.description!,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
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
          if (groups.isNotEmpty || details.status?.isNotEmpty == true) ...[
            _sectionHeading('信息'),
            for (final (index, entry) in groups.entries.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.key, style: theme.textTheme.labelLarge),
                    const SizedBox(height: 6),
                    ComicTags(
                      comic: ComicSummary(
                        sourceId: summary.sourceId,
                        id: summary.id,
                        title: summary.title,
                        tags: entry.value,
                      ),
                      compact: false,
                      colorIndex: index,
                    ),
                  ],
                ),
              ),
            if (details.status?.isNotEmpty == true)
              TagPill(text: details.status!, index: groups.length),
          ],
          const Padding(
            padding: EdgeInsets.only(top: 20, bottom: 12),
            child: Divider(),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '章节',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: controller.descending ? '倒序' : '正序',
                onPressed: controller.loadingChapters
                    ? null
                    : controller.toggleOrder,
                icon: Icon(
                  controller.descending
                      ? Icons.arrow_upward
                      : Icons.arrow_downward,
                ),
              ),
            ],
          ),
          if (controller.hasChapterGroups)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in controller.chapterGroups.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Semantics(
                        selected: entry.key == controller.selectedGroup,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: entry.key == controller.selectedGroup
                                    ? colors.primary
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          child: TextButton(
                            onPressed: () => controller.selectGroup(entry.key),
                            style: TextButton.styleFrom(
                              foregroundColor:
                                  entry.key == controller.selectedGroup
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              shape: const RoundedRectangleBorder(),
                            ),
                            child: Text(entry.value),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  ButtonStyle get _secondaryActionStyle => OutlinedButton.styleFrom(
    minimumSize: const Size(0, 42),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    shape: const StadiumBorder(),
    foregroundColor: Theme.of(context).colorScheme.onSurface,
  );

  ButtonStyle get _primaryActionStyle => FilledButton.styleFrom(
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    shape: const StadiumBorder(),
  );

  Widget _sectionHeading(String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
      ],
    ),
  );

  Widget _chapterButton(ComicChapter chapter, HistoryEntry? previous) {
    final colors = Theme.of(context).colorScheme;
    final selected = previous?.chapterId == chapter.id;
    return TextButton(
      key: ValueKey(chapter.id),
      onPressed: _opening ? null : () => _open(chapter.id),
      style: TextButton.styleFrom(
        minimumSize: const Size(double.infinity, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        backgroundColor: selected
            ? colors.primaryContainer
            : colors.surfaceContainer,
        foregroundColor: selected
            ? colors.onPrimaryContainer
            : colors.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (selected) ...[
            const Icon(Icons.history, size: 18),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              chapter.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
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
  final Future<Uint8List?> Function()? load;
  @override
  State<_DetailCover> createState() => _DetailCoverState();
}

class _DetailCoverState extends State<_DetailCover> {
  late final _bytes = widget.load?.call();
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
