import 'package:oho/ui/comic_detail/comic_detail_header.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/reader/reading_navigation.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';
import 'package:oho/ui/comic_detail/comic_comments_page.dart';
import 'package:oho/ui/comic_detail/comic_cover_page.dart';
import 'package:oho/ui/comic_detail/thumbnail_tile.dart';
import 'package:oho/ui/comic_detail/thumbnail_feedback.dart';
import 'package:oho/ui/downloads/chapter_download_page.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/comics/source_comic_sliver.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/app_floating_action_button.dart';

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
  late final AppLog _log;
  bool _editingFavorite = false;
  bool _editingReadLater = false;
  bool _editingFollowing = false;
  bool _scrolled = false;

  ComicDetailViewModel get _controller =>
      ref.read(comicDetailViewModelProvider(widget.summary));

  @override
  void initState() {
    super.initState();
    _log = ref.read(appLogProvider);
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

  Future<void> _open({
    String? chapterId,
    int? pageIndex,
    bool fromBeginning = false,
  }) async {
    final controller = _controller;
    try {
      final catalog = controller.catalog;
      final directory = controller.directory;
      if (fromBeginning) {
        chapterId = await directory.first();
        pageIndex = 0;
        if (!mounted) return;
      }
      final history = ref.read(historyRepositoryProvider);
      await ReadingNavigation(
        log: _log,
        history: history,
        readLater: ref.read(readLaterRepositoryProvider),
      ).open(
        context,
        comic: controller.identity,
        summary: controller.details.summary,
        explicitChapterId: controller.isGallery
            ? (pageIndex == null ? null : galleryChapterId)
            : chapterId,
        explicitPageIndex: pageIndex,
        resumePolicy: ReadingResumePolicy.requireSavedChapter,
        loadChapter: (id) => catalog.chapter(controller.identity, id),
        adjacentChapter: directory.adjacent,
        chapterDirectory: directory,
      );
    } catch (error, stack) {
      _log.error(
        'reader',
        'Open reader failed',
        error: error,
        stack: stack,
        sourceId: widget.summary.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    }
  }

  Future<void> _refreshInformation() async {
    if (_controller.busy) return;
    try {
      await _controller.refreshInformation();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('信息已刷新')));
      }
    } catch (error, stack) {
      _log.error(
        'comic',
        'Refresh comic information failed',
        error: error,
        stack: stack,
        sourceId: widget.summary.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('刷新失败：$error')));
      }
    }
  }

  Future<void> _download() async {
    final controller = _controller;
    if (!controller.isGallery) {
      final cover = await controller.catalog.cachedCover(
        controller.details.summary,
      );
      if (!mounted) return;
      await openChapterDownloadPage(
        context,
        comic: controller.details.summary,
        directory: controller.directory,
        downloads: ref.read(downloadRepositoryProvider)!,
        cover: cover,
      );
      return;
    }
    try {
      final result = await controller.downloadGallery();
      if (mounted) {
        final message = result.added > 0
            ? '已加入下载队列'
            : result.alreadyQueued > 0
            ? '已在下载队列中，请查看队列状态'
            : result.alreadyDownloaded > 0
            ? '已下载完成，请在本地查看'
            : '没有可加入队列的内容';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error, stack) {
      _log.error(
        'download',
        'Queue gallery download failed',
        error: error,
        stack: stack,
        sourceId: widget.summary.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('下载失败：$error')));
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
    } catch (error, stack) {
      _log.error(
        'clipboard',
        'Copy comic information failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('复制失败：$error')));
      }
    }
  }

  Future<void> _like() async {
    try {
      await _controller.toggleLike();
    } catch (error, stack) {
      _log.error(
        'comic',
        'Update comic like failed',
        error: error,
        stack: stack,
        sourceId: widget.summary.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('点赞操作失败：$error')));
      }
    }
  }

  Future<void> _favorite() async {
    final store = ref.read(favoritesRepositoryProvider);
    if (store == null || _editingFavorite) return;
    setState(() => _editingFavorite = true);
    try {
      final controller = _controller;
      final item = FavoriteItem(
        controller.identity,
        controller.details.summary.title,
        summary: controller.details.summary,
      );
      final sources = ref.read(sourceRepositoryProvider);
      await openEditFavoriteLists(
        context,
        store,
        item,
        sources: sources,
        log: _log,
      );
    } catch (error, stack) {
      _log.error(
        'favorites',
        'Edit comic favorites failed',
        error: error,
        stack: stack,
        sourceId: widget.summary.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('收藏操作失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _editingFavorite = false);
    }
  }

  Future<void> _toggleFollowing(bool included) async {
    if (_editingFollowing) return;
    setState(() => _editingFollowing = true);
    try {
      await _controller.toggleFollowing(included);
    } catch (error, stack) {
      _log.error(
        'following',
        'Toggle following failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('追更操作失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _editingFollowing = false);
    }
  }

  Future<void> _toggleReadLater(bool included) async {
    final store = ref.read(readLaterRepositoryProvider);
    if (store == null || _editingReadLater) return;
    setState(() => _editingReadLater = true);
    try {
      await _controller.toggleReadLater(included);
    } catch (error, stack) {
      _log.error(
        'readLater',
        'Update read later failed',
        error: error,
        stack: stack,
        sourceId: widget.summary.sourceId,
      );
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
    final controller = ref.watch(comicDetailViewModelProvider(widget.summary));
    final favorites = ref.watch(favoritesSnapshotProvider);
    final history = ref.watch(historyEntriesProvider);
    final readLater = ref.watch(readLaterEntriesProvider);
    final following = ref.watch(followingEntriesProvider);
    final followed =
        following.asData?.value.any(
          (entry) => entry.comic.identity.key == controller.identity.key,
        ) ??
        false;
    final followingReady =
        ref.watch(followingRepositoryProvider) != null &&
        following.hasValue &&
        !following.hasError;
    final queued =
        readLater.asData?.value.any(
          (comic) => comic.identity.key == controller.identity.key,
        ) ??
        false;
    final queueReady =
        ref.watch(readLaterRepositoryProvider) != null &&
        !readLater.isLoading &&
        !readLater.hasError;
    final previous = history.asData?.value
        .where((entry) => entry.identity.key == controller.identity.key)
        .firstOrNull;
    final isFavorite =
        favorites.asData?.value.contains(controller.identity) ?? false;
    final store = ref.watch(favoritesRepositoryProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.ready ||
            favorites.isLoading ||
            history.isLoading ||
            readLater.isLoading) {
          final error = controller.detailError;
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : PageError(
                      message: '信息加载失败：$error',
                      onRetry: controller.refresh,
                    ),
            ),
          );
        }
        final chapters = controller.isGallery
            ? <ChapterInfo>[]
            : controller.visibleChapters;
        final thumbs = controller.thumbnails;
        final showPreviews =
            (thumbs != null && (thumbs.items.isNotEmpty || !thumbs.complete)) ||
            controller.preparingThumbnails ||
            controller.thumbnailError != null;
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
          floatingActionButton: _scrolled
              ? AppFloatingActionButton(
                  heroTag: 'comic-detail-top',
                  tooltip: '回到顶部',
                  icon: Icons.arrow_upward,
                  onPressed: () => _scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  ),
                )
              : null,
          body: LoadingOverlay(
            loading: false,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverList.builder(
                  itemCount:
                      chapterRows + 2 + (showPreviews ? thumbRows + 2 : 0),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ComicDetailHeader(
                        controller: controller,
                        previous: previous,
                        isFavorite: isFavorite,
                        queued: queued,
                        queueReady: queueReady,
                        favoritesReady:
                            store != null &&
                            !favorites.isLoading &&
                            !favorites.hasError,
                        canDownload:
                            ref.watch(downloadRepositoryProvider) != null &&
                            controller.details.summary.sourceId != 'local',
                        historyLoading: historyLoading,
                        editingReadLater: _editingReadLater,
                        editingFavorite: _editingFavorite,
                        informationKey: controller.details,
                        cover: ComicThumbnail(
                          content: controller.catalog,
                          summary: controller.details.summary,
                        ),
                        onCover: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => ComicCoverPage(
                              log: _log,
                              load: () => controller.catalog.cover(
                                controller.details.summary,
                              ),
                            ),
                          ),
                        ),
                        onReadLater: () => _toggleReadLater(queued),
                        onFavorite: _favorite,
                        onLike: _like,
                        following: followed,
                        onFollowing:
                            followingReady &&
                                !_editingFollowing &&
                                !controller.busy
                            ? () => _toggleFollowing(followed)
                            : null,
                        onComments: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) =>
                                ComicCommentsPage(comic: controller.identity),
                          ),
                        ),
                        onDownload: _download,
                        onRead: () => _open(),
                        onReadFromBeginning: () => _open(fromBeginning: true),
                      );
                    }
                    if (index > chapterRows + 1) {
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
                              thumbs != null &&
                              identical(controller.thumbnails, thumbs) &&
                              thumbs.error == null) {
                            thumbs.loadNext();
                          }
                        });
                        if (thumbRows > 0 &&
                            controller.thumbnailError == null &&
                            !(thumbs?.loading ?? false)) {
                          return const SizedBox.shrink();
                        }
                        return ThumbnailFeedback(
                          error: controller.thumbnailError,
                          loading:
                              controller.preparingThumbnails ||
                              (thumbs?.loading ?? false),
                          onRetry: controller.retryThumbnails,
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
                                        thumbs!.items.length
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
                                          chapterId: item.chapterId,
                                          pageIndex: item.pageIndex,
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
                          if (controller.canExpand || controller.expanded)
                            _expansionButton(
                              expanded: controller.expanded,
                              onPressed: controller.toggleExpanded,
                              label: controller.expanded
                                  ? '收起章节'
                                  : '显示全部 (${controller.groupChapterCount})',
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
                          Expanded(child: _chapterButton(chapters[first])),
                          const SizedBox(width: 8),
                          Expanded(
                            child: first + 1 < chapters.length
                                ? _chapterButton(chapters[first + 1])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if ((controller.hasRecommendations &&
                        controller.loadingRecommendations) ||
                    controller.recommendationError != null ||
                    controller.recommendations.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      child: Text(
                        '相关推荐',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  if (controller.loadingRecommendations)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    )
                  else if (controller.recommendationError != null)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 180,
                        child: PageError(
                          message: '推荐加载失败：${controller.recommendationError}',
                          onRetry: controller.retryRecommendations,
                        ),
                      ),
                    )
                  else
                    SourceComicSliver(
                      entries: ref
                          .watch(comicDisplayProvider)
                          .prepare(
                            ref.watch(comicAnnotationsProvider).decorate([
                              for (final comic in controller.recommendations)
                                ComicListEntry(
                                  id: comic.identity.key,
                                  identity: comic.identity,
                                  title: comic.title,
                                  summary: comic,
                                  cover: ComicThumbnail(
                                    content: ref.watch(comicRepositoryProvider),
                                    summary: comic,
                                  ),
                                  onOpen: () => openComicDetail(context, comic),
                                  scene: ComicListScene.source,
                                ),
                            ]),
                          ),
                    ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _expansionButton({
    required bool expanded,
    required String label,
    required VoidCallback onPressed,
  }) => TextButton.icon(
    onPressed: onPressed,
    icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
    label: Text(label),
  );

  Widget _chapterButton(ChapterInfo chapter) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      key: ValueKey(chapter.id),
      message: chapter.title,
      triggerMode: TooltipTriggerMode.longPress,
      showDuration: const Duration(seconds: 3),
      child: TextButton(
        onPressed: () => _open(chapterId: chapter.id),
        style: TextButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          backgroundColor: colors.surfaceContainer,
          foregroundColor: colors.onSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(
          chapter.title,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  bool get historyLoading => ref.read(historyEntriesProvider).isLoading;
}
