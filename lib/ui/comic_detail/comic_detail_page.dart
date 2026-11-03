import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/favorites/favorites.dart';
import '../../models/history/history.dart';
import '../../models/reader/reader.dart';
import '../downloads/chapter_download_page.dart';
import '../favorites/favorites_controller.dart';
import '../history/history_controller.dart';
import '../read_later/read_later_controller.dart';
import '../shared/chapter_group_selector.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_tags.dart';
import '../shared/comic_rating.dart';
import '../shared/source_comic_sliver.dart';
import '../favorites/favorite_selection_page.dart';
import 'comic_detail_controller.dart';
import 'comments_page.dart';
import 'cover_image_page.dart';
import 'detail_thumbnail_tile.dart';
import '../../services/comics/comics.dart';
import '../shared/comic_metadata.dart';
import '../shared/page_error.dart';
import '../shared/loading_overlay.dart';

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
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final scrolled = _scroll.offset > 180;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open([String? chapterId, int? pageIndex]) async {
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
        explicitChapterId: controller.isGallery
            ? (pageIndex == null ? null : ComicsService.galleryUnitId)
            : chapterId,
        explicitPageIndex: pageIndex,
        resumePolicy: controller.details.offline
            ? ReadingResumePolicy.firstAvailableChapter
            : ReadingResumePolicy.requireSavedChapter,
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

  Future<void> _refreshInformation() async {
    if (_controller.busy) return;
    try {
      await _controller.refreshInformation();
      if (mounted) {
        setState(() => _descriptionExpanded = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('信息已刷新')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('刷新失败：$error')));
      }
    }
  }

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已复制')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('复制失败：$error')));
      }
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
      if (isFavorite) {
        await openEditFavoriteLists(context, store, item, sources: sources);
      } else {
        await openAddToFavorites(context, store, [item], sources: sources);
      }
      if (mounted) {
        ref.invalidate(networkFavoriteFoldersProvider);
        ref.invalidate(networkFavoriteComicsProvider);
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
        if (!controller.ready ||
            favorites.isLoading ||
            history.isLoading ||
            readLater.isLoading) {
          final error = controller.detailError ?? controller.chapterError;
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : PageError(
                      message: controller.detailError != null
                          ? '信息加载失败：$error'
                          : '章节加载失败：$error',
                      onRetry: controller.refresh,
                    ),
            ),
          );
        }
        final pageError =
            controller.chapterError ?? controller.thumbnails?.error;
        final chapters = controller.isGallery
            ? <ComicChapter>[]
            : controller.visibleChapters;
        final thumbs = controller.thumbnails;
        final chapterRows = (chapters.length + 1) ~/ 2;
        const thumbColumns = 2;
        final thumbRows =
            ((thumbs?.items.length ?? 0) + thumbColumns - 1) ~/ thumbColumns;
        return Scaffold(
          appBar: AppBar(
            title: _scrolled ? Text(controller.details.summary.title) : null,
            bottom: controller.refreshingInformation
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(4),
                    child: LinearProgressIndicator(),
                  )
                : null,
            actions: [
              PopupMenuButton<String>(
                tooltip: '更多',
                icon: const Icon(Icons.more_horiz),
                onSelected: (action) {
                  if (action == 'refreshInformation') {
                    _refreshInformation();
                  } else {
                    _copy(
                      action == 'title'
                          ? controller.details.summary.title
                          : controller.details.summary.id,
                    );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'title', child: Text('复制标题')),
                  const PopupMenuItem(value: 'id', child: Text('复制ID')),
                  if (controller.identity.source != 'local')
                    PopupMenuItem(
                      value: 'refreshInformation',
                      enabled: !controller.busy,
                      child: const Text('刷新信息'),
                    ),
                ],
              ),
            ],
          ),
          floatingActionButton: _scrolled && pageError == null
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
          body: LoadingOverlay(
            loading: false,
            error: pageError == null
                ? null
                : controller.chapterError != null
                ? '章节加载失败：$pageError'
                : '缩略图加载失败：$pageError',
            onRetry: controller.chapterError != null
                ? controller.loadChapters
                : controller.thumbnails?.loadNext,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverList.builder(
                  itemCount:
                      chapterRows + 2 + (thumbs == null ? 0 : thumbRows + 2),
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
                    if (index > chapterRows + 1 && thumbs != null) {
                      final row = index - chapterRows - 2;
                      if (row == 0) {
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            '预览',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        );
                      }
                      if (row > thumbRows) {
                        // Load at the thumbnail boundary, not after recommendations.
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              identical(controller.thumbnails, thumbs) &&
                              thumbs.error == null) {
                            thumbs.loadNext();
                          }
                        });
                        return Column(
                          children: [
                            if (thumbs.loading)
                              const Center(child: CircularProgressIndicator()),
                          ],
                        );
                      }
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Row(
                          children: [
                            for (
                              var column = 0;
                              column < thumbColumns;
                              column++
                            )
                              Expanded(
                                child:
                                    (row - 1) * thumbColumns + column >=
                                        thumbs.items.length
                                    ? const SizedBox.shrink()
                                    : DetailThumbnailTile(
                                        key: ValueKey(
                                          '${identityHashCode(thumbs)}/${thumbs.items[(row - 1) * thumbColumns + column].id}',
                                        ),
                                        thumbnails: thumbs,
                                        item:
                                            thumbs.items[(row - 1) *
                                                    thumbColumns +
                                                column],
                                        onOpen: (item) => _open(
                                          item.chapterId,
                                          item.pageIndex,
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      );
                    }
                    if (index == chapterRows + 1) {
                      if (controller.isGallery) return const SizedBox.shrink();
                      return Column(
                        children: [
                          if (controller.loadingChapters)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(),
                            ),
                          if (!controller.loadingChapters &&
                              controller.chapterError == null &&
                              chapters.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('暂无章节'),
                            ),
                          if (controller.canExpand || controller.expanded)
                            _expansionButton(
                              expanded: controller.expanded,
                              onPressed: controller.toggleExpanded,
                              label: controller.expanded
                                  ? '收起章节'
                                  : '显示全部 (${controller.groupChapterCount}${controller.directory.complete ? '' : '+'})',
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
                if (controller.details.related.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      child: Text(
                        '相关推荐',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  SourceComicSliver(comics: controller.details.related),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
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
                  child: InkWell(
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => CoverImagePage(
                          load: () => controller.catalog.cover(summary),
                        ),
                      ),
                    ),
                    child: _DetailCover(
                      key: ValueKey((
                        controller.catalog,
                        controller.catalog.thumbnailKey(summary),
                      )),
                      load: () => controller.catalog.cover(summary),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      summary.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ComicMetadata(comic: summary, showRating: false),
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
                onPressed: !queueReady || _editingReadLater
                    ? null
                    : () => _toggleReadLater(queued),
                icon: Icon(
                  queued ? Icons.watch_later : Icons.watch_later_outlined,
                ),
                label: Text(queued ? '取消稍后再看' : '稍后再看'),
              ),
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
              if (controller.canComment)
                OutlinedButton.icon(
                  style: _secondaryActionStyle,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => CommentsPage(comic: summary.identity),
                    ),
                  ),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('评论'),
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
                    onPressed:
                        controller.loadingDetails ||
                            controller.detailError != null ||
                            controller.details.offline
                        ? null
                        : controller.isGallery
                        ? () async {
                            try {
                              await ref.read(downloadsProvider)!.enqueue(
                                summary,
                                [
                                  ComicChapter(
                                    id: ComicsService.galleryUnitId,
                                    title: summary.title,
                                    order: 0,
                                  ),
                                ],
                              );
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('已加入下载队列')),
                                );
                              }
                            } catch (error) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('下载失败：$error')),
                                );
                              }
                            }
                          }
                        : () => openChapterDownloadPage(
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
                  onPressed:
                      _opening ||
                          historyLoading ||
                          controller.loadingDetails ||
                          controller.detailError != null
                      ? null
                      : () => _open(),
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
                      controller.isGallery
                          ? '上次阅读：第 ${previous.pageIndex + 1} 页'
                          : '上次阅读：${previous.title} · 第 ${previous.pageIndex + 1} 页',
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (details.offline)
            ListTile(
              leading: const Icon(Icons.offline_pin_outlined),
              title: Text('正在读取离线快照，仅显示已下载内容。源信息更新失败：${details.sourceError}'),
              trailing: IconButton(
                tooltip: '重试在线加载',
                onPressed: controller.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ),

          if (details.description?.trim().isNotEmpty == true) ...[
            _sectionHeading('简介'),
            _description(details.description!),
          ],
          if (summary.rating != null ||
              groups.isNotEmpty ||
              details.status?.isNotEmpty == true) ...[
            _sectionHeading('信息'),
            if (summary.rating case final rating?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ComicRatingStars(rating: rating),
              ),
            for (final (index, entry) in groups.entries.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ComicTags(
                  comic: ComicSummary(
                    sourceId: summary.sourceId,
                    id: summary.id,
                    title: summary.title,
                    tags: entry.value,
                  ),
                  compact: false,
                  colorIndex: index,
                  groupLabel: entry.key,
                ),
              ),
            if (details.status?.isNotEmpty == true)
              TagPill(text: details.status!, index: groups.length),
          ],
          if (!controller.isGallery) ...[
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
              ChapterGroupSelector(
                groups: controller.chapterGroups,
                selected: controller.selectedGroup,
                onSelected: controller.selectGroup,
              ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _expansionButton({
    required bool expanded,
    required String label,
    required VoidCallback onPressed,
  }) => TextButton(
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(expanded ? Icons.expand_less : Icons.expand_more),
        const SizedBox(width: 8),
        Text(label),
      ],
    ),
  );

  Widget _description(String description) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style
          .merge(Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6));
      final painter = TextPainter(
        text: TextSpan(text: description, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 4,
        ellipsis: '…',
      )..layout(maxWidth: constraints.maxWidth);
      final canExpand = painter.didExceedMaxLines;
      painter.dispose();
      final collapsed = canExpand && !_descriptionExpanded;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionArea(
            child: Text(
              description,
              style: style,
              maxLines: collapsed ? 4 : null,
              overflow: collapsed
                  ? TextOverflow.ellipsis
                  : TextOverflow.visible,
            ),
          ),
          if (canExpand)
            Center(
              child: _expansionButton(
                expanded: _descriptionExpanded,
                label: _descriptionExpanded ? '收起简介' : '展开简介',
                onPressed: () => setState(
                  () => _descriptionExpanded = !_descriptionExpanded,
                ),
              ),
            ),
        ],
      );
    },
  );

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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  bool get historyLoading => ref.read(historyEntriesProvider).isLoading;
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
